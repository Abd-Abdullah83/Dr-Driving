; PHASE 3 - menu + highway + parking level (includes Phases 1 and 2)
; ============================================================================
;  DR. DRIVING LITE  -  COAL Final Project
;  Target : 8088 instruction set only (16-bit registers, no 186/286/386 ops)
;  Build  : nasm -f bin <file>.asm -o <file>.com        Run: DOSBox
;  Video  : VGA mode 13h (320x200, 256 colours), double buffered
;  Notes  : no label in this program starts with a dot; shifts by more than
;           one bit use CL; conditional jumps are always short (see LJ macro).
; ============================================================================
bits 16
org 100h

; ---------------------------------------------------------------------------
;  Macros
; ---------------------------------------------------------------------------
; Long conditional jump:  LJ <inverse-condition>, target
; (a short jump over a near jmp, because 8088 conditional jumps are +-127 only)
%assign LJC 0
%macro LJ 2
  %assign LJC LJC+1
  j%1 ljs %+ LJC
  jmp %2
ljs %+ LJC:
%endmacro
%macro JEL 1
  LJ ne,%1
%endmacro
%macro JNEL 1
  LJ e,%1
%endmacro
%macro JLL 1
  LJ ge,%1
%endmacro
%macro JGEL 1
  LJ l,%1
%endmacro
%macro JGL 1
  LJ le,%1
%endmacro
%macro JLEL 1
  LJ g,%1
%endmacro
%macro JBL 1
  LJ ae,%1
%endmacro
%macro JAEL 1
  LJ b,%1
%endmacro
%macro JAL 1
  LJ be,%1
%endmacro
%macro JBEL 1
  LJ a,%1
%endmacro

; shifts by a constant (CL is used for counts > 1, so CL is destroyed)
%macro SHLN 2
  %if %2 == 1
    shl %1,1
  %else
    mov cl,%2
    shl %1,cl
  %endif
%endmacro
%macro SHRN 2
  %if %2 == 1
    shr %1,1
  %else
    mov cl,%2
    shr %1,cl
  %endif
%endmacro
%macro SARN 2
  %if %2 == 1
    sar %1,1
  %else
    mov cl,%2
    sar %1,cl
  %endif
%endmacro

; set text colour and scale (1 = 8x8, 2 = 16x16)
%macro SETTXT 2
  mov byte [tcol],%1
  mov byte [tscale],%2
  mov word [tstep],8*%2
%endmacro

; ---------------------------------------------------------------------------
;  Scan codes (set 1)
; ---------------------------------------------------------------------------
K_ESC    equ 01h
K_1      equ 02h
K_2      equ 03h
K_ENTER  equ 1Ch
K_SPACE  equ 39h
K_UP     equ 48h
K_LEFT   equ 4Bh
K_RIGHT  equ 4Dh
K_DOWN   equ 50h

; ---------------------------------------------------------------------------
;  Game constants
; ---------------------------------------------------------------------------
NCARS    equ 6              ; highway traffic cars
CARCYCLE equ 3600           ; traffic repeats every 360 m (6 cars x 60 m)
PATLEN   equ 7              ; length of the traffic lane pattern
LEVEL_END equ 10000         ; 1000 m  (world unit = 0.1 m)
ACCEL    equ 80             ; speed is 8.8 fixed point km/h per tick
BRAKE    equ 200
DRAG     equ 12
RACCEL   equ 40
MAXREV   equ 12*256
TSPEED   equ 450            ; traffic speed: 45 km/h * 10
LANESTEP equ 22             ; camera slide speed between lanes (1/256 lane)
FUEL_HW  equ 16000
TIME_HW  equ 5600           ; 80 s at 70 ticks per second
FUEL_PK  equ 16000
TIME_PK  equ 6300           ; 90 s

; ---------------------------------------------------------------------------
;  Program entry
; ---------------------------------------------------------------------------
start:
    cld
    mov bx,1000h            ; give back everything but 64 KB
    mov ah,4Ah
    int 21h
    mov bx,0FA0h            ; 64000 bytes for the back buffer
    mov ah,48h
    int 21h
    jnc alloc1_ok
    jmp nomem
alloc1_ok:
    mov [bufseg],ax
%ifdef NEEDSTAT
    mov bx,0FA0h            ; second buffer: pre-rendered static scenery
    mov ah,48h
    int 21h
    jnc alloc2_ok
    jmp nomem
alloc2_ok:
    mov [statseg],ax
%endif
    mov ax,1130h            ; BIOS: get pointer to the 8x8 ROM font
    mov bh,3
    int 10h
    mov [fontoff],bp
    mov [fontseg],es
    push cs
    pop es
    call init_tables
    call gfx_init
    call kbd_install
    call main               ; program specific
exit_dos:
    call kbd_restore
    mov ax,0003h            ; back to text mode
    int 10h
    mov ax,4C00h
    int 21h

nomem:
    mov dx,nomem_msg
    mov ah,09h
    int 21h
    mov ax,4C01h
    int 21h
nomem_msg db 'Not enough memory.',13,10,'$'

; ============================================================================
;  CORE ENGINE
; ============================================================================

; ---------------------------------------------------------------------------
;  init_tables : row offset table (y*320) used by every drawing routine
; ---------------------------------------------------------------------------
init_tables:
    push ax
    push si
    xor ax,ax
    xor si,si
it_loop:
    mov [rowoff+si],ax
    add ax,320
    add si,2
    cmp si,400
    jb it_loop
    pop si
    pop ax
    ret

; ---------------------------------------------------------------------------
;  gfx_init : mode 13h and our own palette
; ---------------------------------------------------------------------------
gfx_init:
    mov ax,0013h
    int 10h
    mov dx,3C8h
    xor al,al
    out dx,al
    inc dx
    mov si,palette
    mov cx,PALN*3
gi_pal:
    lodsb
    out dx,al
    loop gi_pal
    ret

; ---------------------------------------------------------------------------
;  Keyboard: our own INT 9 handler keeps a table of which keys are held
;  (keystate) and a table of "was pressed since last read" flags (keyedge).
; ---------------------------------------------------------------------------
kbd_install:
    mov ax,3509h
    int 21h
    mov [old9off],bx
    mov [old9seg],es
    push cs
    pop es
    mov dx,isr9
    mov ax,2509h
    int 21h
    ret

kbd_restore:
    push ds
    mov dx,[old9off]
    mov ax,[old9seg]
    or ax,ax
    jz kr_none
    mov ds,ax
    mov ax,2509h
    int 21h
kr_none:
    pop ds
    ret

isr9:
    push ax
    push bx
    push ds
    push cs
    pop ds
    in al,60h
    cmp al,0E0h             ; extended prefixes are ignored; the arrow keys
    je isr9_ack             ; then arrive as the same codes as the keypad
    cmp al,0E1h
    je isr9_ack
    mov ah,al
    and al,7Fh
    xor bh,bh
    mov bl,al
    test ah,80h
    jnz isr9_up
    cmp byte [keystate+bx],0
    jne isr9_ack            ; typematic repeat: ignore
    mov byte [keystate+bx],1
    mov byte [keyedge+bx],1
    jmp isr9_ack
isr9_up:
    mov byte [keystate+bx],0
isr9_ack:
    in al,61h
    mov ah,al
    or al,80h
    out 61h,al
    mov al,ah
    out 61h,al
    mov al,20h
    out 20h,al
    pop ds
    pop bx
    pop ax
    iret

; flush_keys : forget every pending key press
flush_keys:
    push ax
    push bx
    xor bx,bx
fk_loop:
    mov byte [keyedge+bx],0
    inc bx
    cmp bx,128
    jb fk_loop
    pop bx
    pop ax
    ret

; wait_key : waits for a new key press, returns scan code in AL.
; Ignores presses during the first second so a held key does not skip it.
wait_key:
    push bx
    push cx
    call flush_keys
    mov cx,70
wk_delay:
    call vsync
    loop wk_delay
    call flush_keys
wk_scan:
    call vsync
    xor bx,bx
wk_loop:
    xor al,al
    xchg al,[keyedge+bx]
    or al,al
    jnz wk_found
    inc bx
    cmp bx,128
    jb wk_loop
    jmp wk_scan
wk_found:
    mov ax,bx
    pop cx
    pop bx
    ret

; ---------------------------------------------------------------------------
;  Frame handling
; ---------------------------------------------------------------------------
vsync:
    push ax
    push dx
    mov dx,3DAh
vs_a:
    in al,dx
    test al,8
    jnz vs_a
vs_b:
    in al,dx
    test al,8
    jz vs_b
    pop dx
    pop ax
    ret

; flip : copy the back buffer to video memory
flip:
    push ax
    push cx
    push si
    push di
    push ds
    mov ax,[bufseg]
    mov ds,ax
    mov ax,0A000h
    mov es,ax
    xor si,si
    xor di,di
    mov cx,32000
    rep movsw
    pop ds
    mov ax,[bufseg]
    mov es,ax
    pop di
    pop si
    pop cx
    pop ax
    ret

; setbuf : make ES point at the back buffer
setbuf:
    push ax
    mov ax,[bufseg]
    mov es,ax
    pop ax
    ret

; ---------------------------------------------------------------------------
;  Drawing primitives (all draw into the back buffer, ES = bufseg)
; ---------------------------------------------------------------------------
; hline : AX = x0, CX = x1 (exclusive), BX = y, SI = colour.  Clipped.
hline:
    push ax
    push cx
    push di
    cmp ax,0
    jge hl_a
    xor ax,ax
hl_a:
    cmp cx,320
    jle hl_b
    mov cx,320
hl_b:
    cmp ax,cx
    jge hl_end
    cmp bx,0
    jl hl_end
    cmp bx,[clipy1]
    jge hl_end
    mov di,bx
    shl di,1
    mov di,[rowoff+di]
    add di,ax
    sub cx,ax
    mov ax,si
    mov ah,al
    shr cx,1
    rep stosw
    jnc hl_end
    stosb
hl_end:
    pop di
    pop cx
    pop ax
    ret

; rect : AX = x, BX = y, CX = width, DX = height, SI = colour.  Clipped.
rect:
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    push bp
    cmp cx,0
    jle rc_end
    cmp dx,0
    jle rc_end
    add cx,ax               ; cx = x1
    add dx,bx               ; dx = y1
    cmp ax,0
    jge rc_a
    xor ax,ax
rc_a:
    cmp cx,320
    jle rc_b
    mov cx,320
rc_b:
    cmp ax,cx
    jge rc_end
    cmp bx,0
    jge rc_c
    xor bx,bx
rc_c:
    mov bp,[clipy1]
    cmp dx,bp
    jle rc_d
    mov dx,bp
rc_d:
    cmp bx,dx
    jge rc_end
    sub cx,ax               ; width
    sub dx,bx               ; rows
    mov di,bx
    shl di,1
    mov di,[rowoff+di]
    add di,ax
    mov bx,cx               ; bx = width
    mov ax,si
    mov ah,al
    mov bp,320
    sub bp,bx               ; bp = stride - width
rc_row:
    mov cx,bx
    shr cx,1
    rep stosw
    jnc rc_even
    stosb
rc_even:
    add di,bp
    dec dx
    jnz rc_row
rc_end:
    pop bp
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; frame : 1 px outline.  AX=x BX=y CX=w DX=h SI=colour
frame:
    push ax
    push bx
    push cx
    push dx
    push cx
    add cx,ax
    call hline              ; top
    pop cx
    push bx
    add bx,dx
    dec bx
    push cx
    add cx,ax
    call hline              ; bottom
    pop cx
    pop bx
    push cx
    mov cx,1
    call rect               ; left
    pop cx
    push ax
    add ax,cx
    dec ax
    push cx
    mov cx,1
    call rect               ; right
    pop cx
    pop ax
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; mulshr8 : AX = (AX * [lw]) >> 8, signed
mulshr8:
    push bx
    push dx
    mov bx,[lw]
    imul bx
    mov al,ah
    mov ah,dl
    pop dx
    pop bx
    ret

; ---------------------------------------------------------------------------
;  Text (glyphs come from the BIOS 8x8 ROM font)
; ---------------------------------------------------------------------------
; drawchar : AL = character, BX = x, DX = y, uses [tcol] and [tscale]
drawchar:
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    push bp
    push ds
    cmp bx,0
    jl dch_end
    cmp dx,0
    jl dch_end
    mov bp,320
    sub bp,[tstep]
    cmp bx,bp
    jg dch_end
    mov bp,200
    sub bp,[tstep]
    cmp dx,bp
    jg dch_end
    xor ah,ah
    mov si,ax
    SHLN si,3
    add si,[fontoff]
    mov ah,[tcol]
    mov cl,[tscale]
    mov di,dx
    shl di,1
    mov di,[rowoff+di]
    add di,bx
    mov bp,[fontseg]
    mov ds,bp
    mov bp,8
    cmp cl,2
    je dch_big
dch_row1:
    lodsb
    mov dl,al
    mov cx,8
    mov bx,di
dch_bit1:
    shl dl,1
    jnc dch_skip1
    mov [es:bx],ah
dch_skip1:
    inc bx
    loop dch_bit1
    add di,320
    dec bp
    jnz dch_row1
    jmp dch_end
dch_big:
dch_row2:
    lodsb
    mov dl,al
    mov cx,8
    mov bx,di
dch_bit2:
    shl dl,1
    jnc dch_skip2
    mov [es:bx],ah
    mov [es:bx+1],ah
    mov [es:bx+320],ah
    mov [es:bx+321],ah
dch_skip2:
    add bx,2
    loop dch_bit2
    add di,640
    dec bp
    jnz dch_row2
dch_end:
    pop ds
    pop bp
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; puts : SI = zero-terminated string, BX = x, DX = y.  BX returns the end x.
puts:
    push ax
    push si
puts_loop:
    lodsb
    or al,al
    jz puts_end
    call drawchar
    add bx,[tstep]
    jmp puts_loop
puts_end:
    pop si
    pop ax
    ret

; putsc : string centred on the screen.  SI = string, DX = y
putsc:
    push ax
    push bx
    push cx
    push dx
    push si
    mov bx,si
    xor cx,cx
pc_len:
    cmp byte [bx],0
    je pc_got
    inc bx
    inc cx
    jmp pc_len
pc_got:
    mov ax,cx
    mov cx,dx               ; keep y
    mul word [tstep]        ; ax = pixel width (DX is destroyed)
    mov dx,cx
    mov bx,320
    sub bx,ax
    shr bx,1
    call puts
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; printnum : AX = value, CX = minimum digits (zero padded), BX = x, DX = y.
; BX returns the x after the last digit.
printnum:
    push ax
    push cx
    push dx
    push si
    push di
    mov di,numbuf+11
    mov byte [di],0
    mov si,10
pn_div:
    push dx
    xor dx,dx
    div si
    add dl,'0'
    dec di
    mov [di],dl
    pop dx
    dec cx
    or ax,ax
    jnz pn_div
pn_pad:
    cmp cx,0
    jle pn_draw
    dec di
    mov byte [di],'0'
    dec cx
    jmp pn_pad
pn_draw:
    mov si,di
    call puts
    pop di
    pop si
    pop dx
    pop cx
    pop ax
    ret

; ---------------------------------------------------------------------------
;  init_rowz : depth of every screen row below the horizon
;  rowz[y] = kproj / (y - hz)      (world units of 0.1 m)
; ---------------------------------------------------------------------------
init_rowz:
    push ax
    push bx
    push cx
    push dx
    push si
    mov bx,[hz]
    inc bx
irz_loop:
    cmp bx,200
    jge irz_end
    mov ax,[kproj]
    xor dx,dx
    mov cx,bx
    sub cx,[hz]
    div cx
    mov si,bx
    shl si,1
    mov [rowz+si],ax
    inc bx
    jmp irz_loop
irz_end:
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ============================================================================
;  OBJECTS : cars, cones and the perspective helpers they share
;  Projection:  screen y = hz + kproj / zr      lane width in pixels = y - hz
; ============================================================================

; zr_to_y : AX = depth (zr)  ->  AX = screen row of the ground at that depth
zr_to_y:
    push cx
    push dx
    cmp ax,6
    jg zy_ok
    mov ax,999
    jmp zy_end
zy_ok:
    mov cx,ax
    mov ax,[kproj]
    xor dx,dx
    div cx
    add ax,[hz]
zy_end:
    pop dx
    pop cx
    ret

; obj_project : AX = lateral position X (1/256 lane), BX = depth zr
; out: CF set if not drawable, else [lw] = lane width px, [dc_yb] = base row,
;      [dc_sx] = screen x of the centre
obj_project:
    push ax
    push bx
    push dx
    cmp bx,10
    jle op_bad
    push ax
    mov ax,[kproj]
    xor dx,dx
    div bx
    mov bx,ax               ; bx = lane width in pixels
    pop ax
    cmp bx,2
    jl op_bad
    cmp bx,300
    jg op_bad
    mov [lw],bx
    mov dx,bx
    add dx,[hz]
    mov [dc_yb],dx
    sub ax,[camx]
    call mulshr8
    add ax,160
    mov [dc_sx],ax
    clc
    jmp op_end
op_bad:
    stc
op_end:
    pop dx
    pop bx
    pop ax
    ret

; draw_car : AX = lateral X, BX = depth zr, SI = body colour
draw_car:
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    push bp
    mov [dc_col],si
    call obj_project
    jc dcar_end
    ; w = 3/4 lane
    mov ax,[lw]
    mov bx,ax
    add ax,bx
    add ax,bx
    shr ax,1
    shr ax,1
    cmp ax,2
    jge dcar_w
    mov ax,2
dcar_w:
    mov [dc_w],ax
    ; h = 5/8 w
    mov bx,ax
    shl ax,1
    shl ax,1
    add ax,bx
    shr ax,1
    shr ax,1
    shr ax,1
    cmp ax,2
    jge dcar_h
    mov ax,2
dcar_h:
    mov [dc_h],ax
    mov bx,ax
    shr bx,1
    shr bx,1
    shr bx,1
    mov [dc_h8],bx          ; h/8
    mov ax,[dc_w]
    mov bx,ax
    shr bx,1
    shr bx,1
    shr bx,1
    mov [dc_w8],bx          ; w/8
    shr ax,1
    mov bx,[dc_sx]
    sub bx,ax
    mov [dc_x0],bx          ; x0 = sx - w/2
    mov ax,[dc_yb]
    sub ax,[dc_h]
    mov [dc_y0],ax          ; y0 = yb - h
%ifdef BONUS
    ; soft shadow under the car
    mov ax,[dc_x0]
    mov bx,[dc_yb]
    mov cx,[dc_w]
    mov dx,[dc_h8]
    inc dx
    mov si,C_DASH
    call rect
%endif
    ; body
    mov ax,[dc_x0]
    mov bx,[dc_y0]
    mov cx,[dc_w]
    mov dx,[dc_h]
    mov si,[dc_col]
    call rect
    ; rear window
    mov ax,[dc_x0]
    add ax,[dc_w8]
    mov bx,[dc_y0]
    add bx,[dc_h8]
    mov cx,[dc_w]
    sub cx,[dc_w8]
    sub cx,[dc_w8]
    mov dx,[dc_h8]
    shl dx,1
    add dx,[dc_h8]          ; 3/8 h
    mov si,C_WINDOW
    call rect
    ; tail lights
    mov bx,[dc_h8]
    mov ax,bx
    shl bx,1
    shl bx,1
    add bx,ax               ; 5/8 h
    add bx,[dc_y0]
    mov cx,[dc_w8]
    inc cx
    mov dx,[dc_h8]
    inc dx
    mov ax,[dc_x0]
    mov di,[dc_w]
    shr di,1
    shr di,1
    shr di,1
    shr di,1
    add ax,di               ; left light x
    mov si,C_TAIL
    call rect
    mov ax,[dc_x0]
    add ax,[dc_w]
    sub ax,di
    sub ax,cx               ; right light x
    call rect
%ifdef BONUS
    ; number plate
    mov ax,[dc_sx]
    mov cx,[dc_w8]
    add cx,[dc_w8]
    inc cx
    mov dx,cx
    shr dx,1
    sub ax,dx               ; plate x
    mov bx,[dc_y0]
    mov dx,[dc_h8]
    shl dx,1
    shl dx,1
    shl dx,1
    sub dx,[dc_h8]
    sub dx,[dc_h8]
    sub dx,[dc_h8]          ; 5/8 h .. placed below the lights row
    add bx,dx
    mov dx,[dc_h8]
    inc dx
    mov si,C_WHITE
    call rect
%endif
dcar_end:
    pop bp
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; draw_cone : AX = lateral X, BX = depth zr
draw_cone:
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    call obj_project
    jc dcone_end
    mov ax,[lw]
    mov bx,ax
    shr ax,1
    shr ax,1
    shr ax,1
    shr ax,1
    inc ax
    shl ax,1
    mov [dc_w],ax           ; cone width  = 2 * (lw/16 + 1)
    mov ax,bx
    shr ax,1
    shr ax,1
    add ax,3
    mov [dc_h],ax           ; cone height = lw/4 + 3
    mov ax,[dc_w]
    shr ax,1
    mov di,[dc_sx]
    sub di,ax               ; x0
    mov bx,[dc_yb]
    sub bx,[dc_h]           ; y0
    mov ax,di
    mov cx,[dc_w]
    mov dx,[dc_h]
    mov si,C_CONE
    call rect               ; orange body
    mov dx,[dc_h]
    shr dx,1
    shr dx,1
    add bx,dx
    inc dx
    mov si,C_WHITE
    call rect               ; white stripe
    mov bx,[dc_yb]
    dec bx
    mov dx,2
    mov si,C_DASH
    call rect               ; dark base
dcone_end:
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; draw_traffic : highway traffic, farthest car first (painter's order)
draw_traffic:
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    push bp
    xor si,si
dt_calc:
    mov ax,[car_z+si]
    sub ax,[carz]
    add ax,[bump]
    mov [tmpzr+si],ax
    add si,2
    cmp si,NCARS*2
    jb dt_calc
dt_pick:
    xor si,si
    mov bp,-1
    mov dx,20               ; nearer than this is hidden anyway
dt_find:
    mov ax,[tmpzr+si]
    cmp ax,dx
    jle dt_nxt
    mov dx,ax
    mov bp,si
dt_nxt:
    add si,2
    cmp si,NCARS*2
    jb dt_find
    cmp bp,-1
    je dt_done
    mov word [tmpzr+bp],0
    mov ax,[car_x+bp]
    mov bx,dx
    mov si,bp
    shr si,1
    mov cl,[car_col+si]
    xor ch,ch
    mov si,cx
    call draw_car
    jmp dt_pick
dt_done:
    pop bp
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; static_state : the fixed Phase 1 picture (also used behind the menu)
static_state:
    mov byte [gamemode],1
    mov word [hz],87
    mov word [kproj],7300
    mov word [bump],100
    call init_rowz
    mov word [camx],0
    mov byte [lane],1
    mov word [carz],4200
    mov word [fracz],0
    mov word [speed],78*256
    mov word [score],4793
    mov word [fuel],8000
    mov word [fuelmax],16000
    mov word [timeleft],3640
    mov word [timemax],5600
    mov word [hitflash],0
    mov word [car_z+0],4360
    mov word [car_x+0],-256
    mov byte [car_col+0],C_BLUE
    mov word [car_z+2],4660
    mov word [car_x+2],256
    mov byte [car_col+1],C_TEAL
    mov word [car_z+4],5140
    mov word [car_x+4],0
    mov byte [car_col+2],C_CARWHITE
    mov word [car_z+6],0
    mov word [car_z+8],0
    mov word [car_z+10],0
    ret

; ============================================================================
;  ROAD : perspective 3-lane road with dashed lane lines (rows hz+1 .. 166)
;  The bonus layout adds kerbs, pavement joints, tar seams and shaded asphalt
;  bands.  All of them are tied to the distance driven, so they flow towards
;  the player while the car moves and stand still when it stops.
; ============================================================================
; zmod : DX = [zw] mod CX   (clobbers AX)
zmod:
    mov ax,[zw]
    xor dx,dx
    div cx
    ret

draw_hw_road:
    mov bx,[hz]
    inc bx
dhw_row:
    cmp bx,167
    jl dhw_go
    jmp dhw_end
dhw_go:
    mov ax,bx
    sub ax,[hz]
    mov [lw],ax             ; lane width in pixels on this row
    mov cx,ax
    shr cx,1
    shr cx,1
    shr cx,1
    shr cx,1
    shr cx,1
    inc cx
    mov [ew],cx             ; edge line width
    mov si,bx
    shl si,1
    mov ax,[rowz+si]
    add ax,[carz]
    mov [zw],ax             ; world distance of this row
    mov ax,-384             ; road edge: 1.5 lanes left of the centre lane
    sub ax,[camx]
    call mulshr8
    add ax,160
    mov [xl],ax
    mov ax,384
    sub ax,[camx]
    call mulshr8
    add ax,160
    mov [xr],ax
%ifdef BONUS
    mov cx,[lw]             ; kerb stones, alternate every 5 m
    shr cx,1
    shr cx,1
    shr cx,1
    shr cx,1
    inc cx
    mov [cw],cx
    mov cx,100
    call zmod
    mov si,C_CURBA
    cmp dx,50
    jb dhw_kerb
    mov si,C_CURBB
dhw_kerb:
    mov ax,[xl]
    sub ax,[cw]
    mov cx,[xl]
    call hline
    mov ax,[xr]
    mov cx,[xr]
    add cx,[cw]
    call hline
    mov cx,120              ; pavement joints
    call zmod
    cmp dx,5
    jae dhw_noj
    mov si,C_JOINT
    xor ax,ax
    mov cx,[xl]
    sub cx,[cw]
    call hline
    mov ax,[xr]
    add ax,[cw]
    mov cx,320
    call hline
dhw_noj:
%endif
    mov ax,[xl]
    mov cx,[xr]
    mov si,C_WHITE
    call hline              ; white band = edge lines
%ifdef BONUS
    mov cx,400              ; tar seam across the road every 40 m
    call zmod
    mov si,C_SEAM
    cmp dx,7
    jb dhw_asph
    mov cx,160              ; shaded bands of asphalt
    call zmod
    mov si,C_ROADD
    cmp dx,80
    jb dhw_asph
    mov si,C_ROADM
dhw_asph:
%else
    mov si,[roadcol]
%endif
    mov ax,[xl]
    add ax,[ew]
    mov cx,[xr]
    sub cx,[ew]
    call hline              ; asphalt between them
    mov cx,80               ; dashed lane lines: on 4 m, off 4 m
    call zmod
    cmp dx,40
    jae dhw_next
    mov cx,[lw]
    shr cx,1
    shr cx,1
    shr cx,1
    shr cx,1
    inc cx
    mov [ew],cx             ; dash width
    mov ax,-128
    sub ax,[camx]
    call mulshr8
    add ax,160
    mov cx,ax
    add cx,[ew]
    mov si,C_WHITE
    call hline
    mov ax,128
    sub ax,[camx]
    call mulshr8
    add ax,160
    mov cx,ax
    add cx,[ew]
    call hline
dhw_next:
    inc bx
    jmp dhw_row
dhw_end:
    ret

; ============================================================================
;  HUD parts shared by every layout
; ============================================================================
; hud_time : vertical time bar on the left (red = time left) and its label
hud_time:
    mov word [clipy1],200
    SETTXT C_WHITE,1
    mov bx,3
    mov dx,3
    mov si,s_time
    call puts
    mov ax,9
    mov bx,14
    mov cx,6
    mov dx,120
    mov si,C_BARBG
    call rect
    mov ax,[timeleft]
    mov bx,120
    mul bx
    div word [timemax]      ; ax = bar height 0..120
    mov dx,ax
    mov bx,134
    sub bx,ax
    mov ax,9
    mov cx,6
    mov si,C_RED
    call rect
    ret

; hud_hw_text : DIST and SCORE of the highway level
hud_hw_text:
    SETTXT C_WHITE,1
    mov bx,40
    mov dx,3
    mov si,s_dist
    call puts
    mov ax,[carz]
    xor dx,dx
    mov cx,10
    div cx                  ; metres
    mov dx,3
    mov cx,1
    call printnum
    mov si,s_of
    call puts
    SETTXT C_YELLOW,1
    mov bx,40
    mov dx,13
    mov si,s_score
    call puts
    mov ax,[score]
    mov cx,1
    call printnum
    ret

; hud_crash : red "CRASH" flash after a collision
hud_crash:
    cmp word [hitflash],0
    je hc_end
    SETTXT C_RED,2
    mov dx,44
    mov si,s_crash
    call putsc
hc_end:
    ret


; ============================================================================
;  COCKPIT PARTS shared by both layouts : bonnet curve and wheel ring
; ============================================================================
; draw_bonnet : orange bonnet, rows 143..166, curved top edge
draw_bonnet:
    xor di,di
dbn_row:
    mov bx,143
    add bx,di
    mov dl,[bonnet_dx+di]
    xor dh,dh
    mov ax,160
    sub ax,dx
    mov cx,160
    add cx,dx
    inc cx
    mov si,C_ORANGE
%ifdef BONUS
    cmp di,2
    jae dbn_b1
    mov si,C_ORANGE2
    jmp dbn_col
dbn_b1:
    cmp di,14
    jb dbn_col
    mov si,C_ORANGE3
%else
    cmp di,2
    jae dbn_col
    mov si,C_ORANGE2
%endif
dbn_col:
    call hline
    inc di
    cmp di,24
    jb dbn_row
    ret

; draw_wheel_ring : the dark ring of the steering wheel (bottom right)
draw_wheel_ring:
    xor di,di
dw_row:
    mov bx,137
    add bx,di
    mov dl,[wheel_ow+di]
    xor dh,dh               ; dx = outer half width
    mov cl,[wheel_iw+di]
    xor ch,ch               ; cx = inner half width (0 = solid row)
    mov si,C_RING
    or cx,cx
    jnz dw_ring
    mov ax,302
    sub ax,dx
    mov cx,302
    add cx,dx
    inc cx
    call hline
    jmp dw_next
dw_ring:
    mov ax,302
    sub ax,dx
    mov bp,302
    sub bp,cx
    push cx
    mov cx,bp
    call hline              ; left part of the ring
    pop cx
    mov ax,303
    add ax,cx
    mov cx,302
    add cx,dx
    inc cx
    call hline              ; right part of the ring
dw_next:
    inc di
    cmp di,63
    jb dw_row
    ret


; ============================================================================
;  SCENE (simple orange layout of Figures 1 and 2)
; ============================================================================

; draw_hw_world : sky, grass, 3-lane road with dashed lane lines
draw_hw_world:
    mov word [clipy1],167
    xor ax,ax
    xor bx,bx
    mov cx,320
    mov dx,[hz]
    mov si,C_SKY
    call rect
    xor ax,ax
    mov bx,[hz]
    mov cx,320
    mov dx,167
    sub dx,bx
    mov si,C_GRASS
    call rect
    call draw_hw_road
    ret

; draw_cockpit : orange bonnet, dashboard and steering wheel
draw_cockpit:
    mov word [clipy1],200
    call draw_bonnet
    xor ax,ax               ; dashboard
    mov bx,167
    mov cx,320
    mov dx,33
    mov si,C_DASH
    call rect
    xor ax,ax
    mov bx,167
    mov cx,320
    mov dx,1
    mov si,C_DASHL
    call rect
    call draw_wheel
    ret

; draw_wheel : ring, horizontal spoke and hub
draw_wheel:
    call draw_wheel_ring
    mov ax,264
    mov bx,179
    mov cx,72
    mov dx,6
    mov si,C_RING
    call rect
    xor di,di
dw_hub:
    mov bx,170
    add bx,di
    mov dl,[hub_hw+di]
    xor dh,dh
    mov ax,302
    sub ax,dx
    mov cx,302
    add cx,dx
    inc cx
    mov si,C_HUB
    call hline
    inc di
    cmp di,25
    jb dw_hub
    ret

; ---------------------------------------------------------------------------
;  HUD elements
; ---------------------------------------------------------------------------
; hud_speed : speed box with the 3 digit speed and km/h
hud_speed:
    mov word [clipy1],200
    mov ax,97
    mov bx,172
    mov cx,60
    mov dx,27
    mov si,C_LGRAY
    call rect
    mov ax,98
    mov bx,173
    mov cx,58
    mov dx,25
    mov si,C_RING
    call rect
    mov ax,[speed]
    or ax,ax
    jns hs_pos
    neg ax
hs_pos:
    mov al,ah
    xor ah,ah               ; whole km/h
    SETTXT C_YELLOW,2
    mov bx,103
    mov dx,174
    mov cx,3
    call printnum
    SETTXT C_MID,1
    mov bx,111
    mov dx,190
    mov si,s_kmh
    call puts
    ret

; hud_fuel : fuel bar, turns red when the tank is nearly empty
hud_fuel:
    mov word [clipy1],200
    SETTXT C_LGRAY,1
    mov bx,173
    mov dx,169
    mov si,s_fuel
    call puts
    mov ax,173
    mov bx,179
    mov cx,60
    mov dx,11
    mov si,C_LGRAY
    call rect
    mov ax,174
    mov bx,180
    mov cx,58
    mov dx,9
    mov si,C_RING
    call rect
    mov ax,[fuel]
    mov bx,58
    mul bx
    div word [fuelmax]
    mov cx,ax               ; filled width
    mov ax,[fuelmax]
    xor dx,dx
    mov bx,5
    div bx                  ; low-fuel limit = 20 %
    mov si,C_GREEN
    cmp [fuel],ax
    jae hf_ok
    mov si,C_RED
hf_ok:
    mov ax,174
    mov bx,180
    mov dx,9
    call rect
    SETTXT C_MID,1
    mov bx,173
    mov dx,192
    mov si,s_e
    call puts
    mov bx,225
    mov si,s_f
    call puts
    ret

; scene_prepare : the simple layout needs no pre-rendered scenery
scene_prepare:
    ret

; render_highway : the whole highway frame into the back buffer
render_highway:
    call setbuf
    call draw_hw_world
    call draw_traffic
    call draw_cockpit
    call hud_time
    call hud_hw_text
    call hud_speed
    call hud_fuel
    call hud_crash
    ret

; ============================================================================
;  PARKING pieces shared by both layouts
; ============================================================================
BAY_Z0 equ 60
BAY_Z1 equ 115

; pk_bay : the green P bay, the slot lines and the big P
pk_bay:
    ; rows of the bay: far edge .. near edge
    mov ax,BAY_Z1
    sub ax,[carz]
    add ax,[bump]
    call zr_to_y
    mov [by_far],ax
    mov ax,BAY_Z0
    sub ax,[carz]
    add ax,[bump]
    call zr_to_y
    mov [by_near],ax
    mov bx,[by_far]
    mov ax,[hz]
    inc ax
    cmp bx,ax
    jge pw_start
    mov bx,ax
pw_start:
pw_row:
    cmp bx,[by_near]
    jg pw_rows_end
    cmp bx,167
    jge pw_rows_end
    mov ax,bx
    sub ax,[hz]
    mov [lw],ax
    mov ax,-128             ; bay floor between the two centre dividers
    sub ax,[camx]
    call mulshr8
    add ax,160
    mov [xl],ax
    mov ax,128
    sub ax,[camx]
    call mulshr8
    add ax,160
    mov cx,ax
    mov ax,[xl]
    mov si,C_BAY
    call hline
    xor di,di
pw_x:                       ; the six slot divider lines
    mov ax,[slot_x+di]
    sub ax,[camx]
    call mulshr8
    add ax,160
    mov cx,ax
    inc cx
    cmp word [lw],40
    jl pw_thin
    inc cx
pw_thin:
    mov si,C_WHITE
    call hline
    add di,2
    cmp di,12
    jb pw_x
    inc bx
    jmp pw_row
pw_rows_end:
    mov bx,[by_near]        ; front line and rear line of the bay row
    call pk_cross
    inc bx
    call pk_cross
    mov bx,[by_far]
    call pk_cross
    ; the big P
    mov ax,[by_far]
    mov bx,[hz]
    inc bx
    cmp ax,bx
    jge pw_p1
    mov ax,bx
pw_p1:
    mov bx,[by_near]
    cmp bx,166
    jle pw_p2
    mov bx,166
pw_p2:
    add ax,bx
    shr ax,1                ; middle row of the visible bay
    mov [pk_ym],ax
    cmp ax,152
    jge pw_end
    sub ax,[hz]
    cmp ax,14
    jl pw_end
    mov [lw],ax
    xor ax,ax
    sub ax,[camx]
    call mulshr8
    add ax,160
    sub ax,8
    mov bx,ax
    mov dx,[pk_ym]
    sub dx,8
    SETTXT C_WHITE,2
    mov al,'P'
    call drawchar
pw_end:
    ret

; pk_cross : BX = row.  White line across all five slots.
pk_cross:
    push ax
    push cx
    push si
    mov ax,[hz]
    cmp bx,ax
    jle pcr_end
    cmp bx,167
    jge pcr_end
    sub ax,bx
    neg ax
    mov [lw],ax
    mov ax,-640
    sub ax,[camx]
    call mulshr8
    add ax,160
    push ax
    mov ax,640
    sub ax,[camx]
    call mulshr8
    add ax,161
    mov cx,ax
    pop ax
    mov si,C_WHITE
    call hline
pcr_end:
    pop si
    pop cx
    pop ax
    ret

; hud_pk_text : SCORE (left) and the PARKING banner (top centre)
hud_pk_text:
    mov word [clipy1],200
    mov ax,88
    mov bx,1
    mov cx,144
    mov dx,13
    mov si,C_RING
    call rect
    mov ax,88
    mov bx,1
    mov cx,144
    mov dx,13
    mov si,C_LGRAY
    call frame
    SETTXT C_WHITE,1
    mov bx,92
    mov dx,4
    mov si,s_banner
    call puts
    SETTXT C_YELLOW,1
    mov bx,40
    mov dx,16
    mov si,s_score
    call puts
    mov ax,[score]
    mov cx,1
    call printnum
    ret

; hud_sensor : distance text and the 8 segment bar (green, yellow, red)
hud_sensor:
    mov word [clipy1],200
    SETTXT C_LGRAY,1
    mov bx,108
    mov dx,124
    mov si,s_sensor
    call puts
    mov ax,[sensor_d]
    cmp ax,999
    jbe hsn_ok
    mov ax,999
hsn_ok:
    xor dx,dx
    mov cx,10
    div cx                  ; ax = metres, dx = tenths
    mov [pk_tmp],dx
    mov dx,124
    mov cx,1
    call printnum
    mov si,s_dot
    call puts
    mov ax,[pk_tmp]
    mov cx,1
    call printnum
    mov si,s_m
    call puts
    ; lit segments = number of thresholds >= distance
    xor cx,cx
    xor di,di
hsn_cnt:
    mov ax,[sens_thr+di]
    cmp ax,[sensor_d]
    jb hsn_cn2
    inc cx
hsn_cn2:
    add di,2
    cmp di,16
    jb hsn_cnt
    xor di,di               ; segment index
hsn_seg:
    mov si,C_SEGOFF
    cmp di,cx
    jae hsn_draw
    mov si,C_GREEN
    cmp di,3
    jb hsn_draw
    mov si,C_YELLOW
    cmp di,6
    jb hsn_draw
    mov si,C_RED
hsn_draw:
    mov ax,di
    mov dx,10
    mul dx
    add ax,121
    mov bx,133
    push cx
    mov cx,8
    mov dx,5
    call rect
    pop cx
    inc di
    cmp di,8
    jb hsn_seg
    ret


; ============================================================================
;  PARKING SCENE (simple layout of Figure 2)
; ============================================================================
; draw_pk_world : sky, hedge, asphalt, the green P bay and the slot lines
draw_pk_world:
    mov word [clipy1],167
    xor ax,ax
    xor bx,bx
    mov cx,320
    mov dx,[hz]
    mov si,C_SKY
    call rect
    xor ax,ax
    mov bx,[hz]
    mov cx,320
    mov dx,22
    mov si,C_HEDGE
    call rect
    xor ax,ax
    mov bx,[hz]
    add bx,22
    mov cx,320
    mov dx,167
    sub dx,bx
    mov si,C_ASPH
    call rect
    call pk_bay
    ret

render_parking:
    call setbuf
    call draw_pk_world
    call draw_pobjs
    call draw_cockpit
    call hud_time
    call hud_pk_text
    call hud_speed
    call hud_fuel
    call hud_sensor
    call hud_crash
    ret

; draw_pobjs : parked cars and cones of the parking lot (far to near)
draw_pobjs:
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    xor di,di
dpo_loop:
    mov ax,[po_z0+di]
    sub ax,[carz]
    add ax,[bump]
    mov bx,ax
    mov ax,[po_x+di]
    mov si,di
    shr si,1
    cmp byte [po_kind+si],0
    jne dpo_cone
    mov dl,[po_col+si]
    xor dh,dh
    mov si,dx
    call draw_car
    jmp dpo_next
dpo_cone:
    call draw_cone
dpo_next:
    add di,2
    cmp di,NPO*2
    jb dpo_loop
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret


; ============================================================================
;  GAME COMMON : controls / physics shared by both levels, end screen
; ============================================================================

; lane_input : Left / Right arrow = move one lane (edge triggered, nothing at
; the outermost lane)
lane_input:
    push ax
    xor al,al
    xchg al,[keyedge+K_LEFT]
    or al,al
    jz li_right
    cmp byte [lane],0
    je li_right
    dec byte [lane]
li_right:
    xor al,al
    xchg al,[keyedge+K_RIGHT]
    or al,al
    jz li_end
    mov al,[maxlane]
    cmp [lane],al
    jae li_end
    inc byte [lane]
li_end:
    pop ax
    ret

; physics : camera slide, speed (gas / brake / reverse / drag), movement,
; fuel and time.  Everything the two levels have in common.
physics:
    push ax
    push bx
    push cx
    push dx
    ; ---- camera eases towards the middle of the chosen lane
    mov al,[lane]
    sub al,[lanectr]
    cbw
    mov cl,8
    shl ax,cl               ; target = (lane - centre) * 256
    mov bx,[camx]
    cmp bx,ax
    je ph_cam_end
    jl ph_cam_up
    sub bx,LANESTEP
    cmp bx,ax
    jge ph_cam_set
    mov bx,ax
    jmp ph_cam_set
ph_cam_up:
    add bx,LANESTEP
    cmp bx,ax
    jle ph_cam_set
    mov bx,ax
ph_cam_set:
    mov [camx],bx
ph_cam_end:
    ; ---- speed
    mov ax,[speed]
    cmp byte [keystate+K_SPACE],0
    jne ph_brake
    cmp byte [keystate+K_UP],0
    jne ph_gas
    cmp byte [keystate+K_DOWN],0
    je ph_coast
    cmp ax,0                ; Down only reverses when the car is stopped
    jg ph_coast             ; (or already reversing); it never brakes
    sub ax,RACCEL
    cmp ax,-MAXREV
    jge ph_spd_done
    mov ax,-MAXREV
    jmp ph_spd_done
ph_gas:
    cmp ax,0
    jl ph_brake             ; gas while reversing slows the car first
    add ax,ACCEL
    cmp ax,[maxspd]
    jle ph_spd_done
    mov ax,[maxspd]
    jmp ph_spd_done
ph_brake:                   ; gradually to 0 from either direction
    cmp ax,0
    jg ph_bpos
    jl ph_bneg
    jmp ph_spd_done
ph_bpos:
    sub ax,BRAKE
    jge ph_spd_done
    xor ax,ax
    jmp ph_spd_done
ph_bneg:
    add ax,BRAKE
    jle ph_spd_done
    xor ax,ax
    jmp ph_spd_done
ph_coast:
    cmp ax,0
    jg ph_cpos
    jl ph_bneg              ; reverse released: stop quickly
    jmp ph_spd_done
ph_cpos:
    sub ax,DRAG
    jge ph_spd_done
    xor ax,ax
ph_spd_done:
    mov [speed],ax
    ; ---- move: units per tick = speed * 10 / 65536 (kept as 1/256 units)
    mov bx,10
    imul bx
    mov al,ah
    mov ah,dl
    add ax,[fracz]
    mov [fracz],ax
    mov cl,8
    sar ax,cl
    and word [fracz],0FFh
    mov [movz],ax
    add [carz],ax
    ; ---- fuel: only burns while the car moves
    mov ax,[speed]
    or ax,ax
    jz ph_fuel_end
    jns ph_fabs
    neg ax
ph_fabs:
    mov al,ah
    xor ah,ah
    mov cl,5
    shr ax,cl
    inc ax                  ; 1 + km/h / 32 per tick
    mov bx,[fuel]
    cmp bx,ax
    ja ph_fsub
    xor bx,bx
    jmp ph_fset
ph_fsub:
    sub bx,ax
ph_fset:
    mov [fuel],bx
ph_fuel_end:
    ; ---- time
    cmp word [timeleft],0
    je ph_time_end
    dec word [timeleft]
ph_time_end:
    cmp word [hitflash],0
    je ph_end
    dec word [hitflash]
ph_end:
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; do_hit : collision penalty (car stops, score -50, never below 0)
do_hit:
    push ax
    mov word [speed],0
    mov word [fracz],0
    mov ax,[score]
    sub ax,50
    jnc dh_set
    xor ax,ax
dh_set:
    mov [score],ax
    mov word [hitflash],45
    pop ax
    ret

; show_end : SI = title.  Draws a message box over the last frame, waits.
show_end:
    call setbuf
    mov word [clipy1],200
    mov ax,26
    mov bx,56
    mov cx,268
    mov dx,76
    mov si,C_LGRAY
    call rect
    mov ax,28
    mov bx,58
    mov cx,264
    mov dx,72
    mov si,C_RING
    call rect
    mov si,[endtitle]
    SETTXT C_YELLOW,2
    mov dx,66
    call putsc
    SETTXT C_WHITE,1
    mov bx,112
    mov dx,92
    mov si,s_score
    call puts
    mov ax,[score]
    mov cx,1
    call printnum
    SETTXT C_MID,1
    mov dx,110
    mov si,s_press
    call putsc
    call flip
    call wait_key
    mov [lastkey],al
    ret

; ============================================================================
;  HIGHWAY LEVEL (Phase 2)
; ============================================================================
; set_car_look : BX = car index -> lateral position and colour from the pattern
set_car_look:
    push ax
    push cx
    push si
    xor ah,ah
    mov al,[car_pi+bx]
    mov si,ax
    mov al,[pat+si]
    xor ah,ah
    dec ax
    mov cl,8
    shl ax,cl
    mov si,bx
    shl si,1
    mov [car_x+si],ax
    mov al,[car_pi+bx]
    add al,bl
    and al,3
    xor ah,ah
    mov si,ax
    mov al,[colors+si]
    mov [car_col+bx],al
    pop si
    pop cx
    pop ax
    ret

; recycle_car : SI = byte offset (2*index).  Sends the car to the far end of
; the repeating traffic pattern.
recycle_car:
    push ax
    push bx
    add word [car_z+si],CARCYCLE
    mov bx,si
    shr bx,1
    mov al,[car_pi+bx]
    inc al
    cmp al,PATLEN
    jb rcy_ok
    xor al,al
rcy_ok:
    mov [car_pi+bx],al
    call set_car_look
    pop bx
    pop ax
    ret

hw_init:
    mov byte [gamemode],1
    mov word [hz],87
    mov word [kproj],7300
    mov word [bump],100
    call init_rowz
    mov byte [lane],1
    mov byte [lanectr],1
    mov byte [maxlane],2
    mov word [camx],0
    mov word [carz],0
    mov word [fracz],0
    mov word [speed],0
    mov word [maxspd],120*256
    mov word [score],0
    mov word [scorefrac],0
    mov word [tfrac],0
    mov word [fuel],FUEL_HW
    mov word [fuelmax],FUEL_HW
    mov word [timeleft],TIME_HW
    mov word [timemax],TIME_HW
    mov word [hitflash],0
    mov byte [endflag],0
    xor bx,bx
hi_car:
    mov ax,bx
    mov cx,600
    mul cx
    add ax,1500
    mov si,bx
    shl si,1
    mov [car_z+si],ax
    mov [car_pi+bx],bl
    call set_car_look
    inc bx
    cmp bx,NCARS
    jb hi_car
    call scene_prepare
    call flush_keys
    ret

hw_update:
    call lane_input
    call physics
    ; score: +10 for every 10 m driven forward
    mov ax,[movz]
    cmp ax,0
    jle hu_noscore
    add ax,[scorefrac]
hu_sc:
    cmp ax,100
    jb hu_scset
    sub ax,100
    add word [score],10
    jmp hu_sc
hu_scset:
    mov [scorefrac],ax
hu_noscore:
    cmp word [carz],0       ; cannot reverse behind the start line
    jge hu_traffic
    mov word [carz],0
    mov word [speed],0
hu_traffic:
    ; traffic drives towards the player at 45 km/h plus our own speed,
    ; so it keeps moving even when we stand still
    mov ax,[tfrac]
    add ax,TSPEED
    mov [tfrac],ax
    mov cl,8
    shr ax,cl
    and word [tfrac],0FFh
    mov [tmovz],ax
    xor si,si
hu_car:
    mov ax,[car_z+si]
    sub ax,[tmovz]
    mov [car_z+si],ax
    sub ax,[carz]           ; ax = car position relative to our front
    cmp ax,-60
    jge hu_chk
    call recycle_car        ; it has passed us
    jmp hu_next
hu_chk:
    cmp word [speed],0      ; we are stopped: traffic steers round us
    jne hu_coll
    cmp ax,400
    jge hu_coll
    mov bx,[car_x+si]
    mov dx,bx
    sub dx,[camx]           ; sideways offset from us
    mov cx,dx
    jns hu_s1
    neg cx
hu_s1:
    cmp cx,256              ; already a whole lane away
    jge hu_coll
    cmp dx,0
    jl hu_left
    cmp bx,256
    jge hu_left             ; no lane to the right of the road
    add bx,4
    jmp hu_snew
hu_left:
    cmp bx,-256
    jle hu_right
    sub bx,4
    jmp hu_snew
hu_right:
    add bx,4
hu_snew:
    mov [car_x+si],bx
hu_coll:
    cmp ax,25
    jge hu_next
    cmp ax,-55
    jle hu_next
    mov bx,[car_x+si]
    sub bx,[camx]
    jns hu_abs
    neg bx
hu_abs:
    cmp bx,165              ; overlap sideways?
    jge hu_next
    call do_hit
    call recycle_car
hu_next:
    add si,2
    cmp si,NCARS*2
    jb hu_car
    ; end of level tests
    cmp word [carz],LEVEL_END
    jl hu_t1
    mov byte [endflag],1
    mov word [endtitle],s_done
    ret
hu_t1:
    cmp word [timeleft],0
    jne hu_t2
    mov byte [endflag],2
    mov word [endtitle],s_timeup
    ret
hu_t2:
    cmp word [fuel],0
    jne hu_t3
    mov byte [endflag],3
    mov word [endtitle],s_nofuel
hu_t3:
    ret

; run_highway : returns AL = 0 if the player quit with ESC, 1 if it ended
run_highway:
    call hw_init
hw_loop:
    xor al,al
    xchg al,[keyedge+K_ESC]
    or al,al
    jnz hw_quit
    call hw_update
    call render_highway
    call vsync
    call flip
    cmp byte [endflag],0
    je hw_loop
    mov si,[endtitle]
    call show_end
    mov al,1
    ret
hw_quit:
    xor al,al
    ret

pat       db 1,0,2,1,2,0,1
colors    db C_BLUE,C_TEAL,C_CARRED,C_CARWHITE
scorefrac dw 0
tfrac     dw 0
tmovz       dw 0
movz        dw 0
endtitle  dw 0
lastkey   db 0
s_done    db 'LEVEL COMPLETE',0
s_timeup  db 'TIME UP!',0
s_nofuel  db 'OUT OF FUEL!',0
s_press   db 'Press a key',0

; ============================================================================
;  PARKING LEVEL (Phase 3)
; ============================================================================
PHW equ 77                  ; half width of our car (1/256 lane)

pk_init:
    mov byte [gamemode],2
    mov word [hz],67
    mov word [kproj],3300
    mov word [bump],35
    call init_rowz
    mov byte [lane],0
    mov byte [lanectr],2
    mov byte [maxlane],4
    mov word [camx],-512
    mov word [carz],0
    mov word [fracz],0
    mov word [speed],0
    mov word [maxspd],25*256
    mov word [score],1000
    mov word [fuel],FUEL_PK
    mov word [fuelmax],FUEL_PK
    mov word [timeleft],TIME_PK
    mov word [timemax],TIME_PK
    mov word [hitflash],0
    mov word [hitcool],0
    mov word [sensor_d],999
    mov byte [endflag],0
    call scene_prepare
    call flush_keys
    ret

; pk_collide : AL = 1 if our car overlaps a parked car or a cone
pk_collide:
    push bx
    push di
    xor di,di
pcl_loop:
    mov ax,[camx]
    sub ax,[po_x+di]
    jns pcl_abs
    neg ax
pcl_abs:
    mov bx,[po_hw+di]
    add bx,PHW
    cmp ax,bx
    jge pcl_next
    mov ax,[carz]
    add ax,8                ; our front bumper
    cmp ax,[po_z0+di]
    jle pcl_next
    mov ax,[carz]
    sub ax,32               ; our rear bumper
    cmp ax,[po_z1+di]
    jge pcl_next
    mov al,1
    jmp pcl_end
pcl_next:
    add di,2
    cmp di,NPO*2
    jb pcl_loop
    xor al,al
pcl_end:
    pop di
    pop bx
    ret

; pk_sensor : distance (0.1 m) from our car to the nearest object
pk_sensor:
    push ax
    push bx
    push dx
    push di
    mov word [sensor_d],9999
    xor di,di
psn_loop:
    mov bx,[carz]
    add bx,8
    mov ax,[po_z0+di]
    sub ax,bx
    jg psn_gz
    mov ax,[carz]
    sub ax,32
    sub ax,[po_z1+di]
    jg psn_gz
    xor ax,ax
psn_gz:
    mov [gapz],ax
    mov ax,[camx]
    sub ax,[po_x+di]
    jns psn_abs
    neg ax
psn_abs:
    sub ax,[po_hw+di]
    sub ax,PHW
    jg psn_gx
    xor ax,ax
psn_gx:
    mov bx,25               ; one lane = 2.5 m = 25 units
    mul bx
    mov al,ah
    mov ah,dl
    mov bx,[gapz]
    cmp ax,bx
    jge psn_mx
    xchg ax,bx
psn_mx:                     ; ax = larger gap, bx = smaller gap
    shr bx,1
    add ax,bx
    cmp ax,[sensor_d]
    jge psn_next
    mov [sensor_d],ax
psn_next:
    add di,2
    cmp di,NPO*2
    jb psn_loop
    pop di
    pop dx
    pop bx
    pop ax
    ret

pk_update:
    mov ax,[carz]
    mov [pre_carz],ax
    mov ax,[camx]
    mov [pre_camx],ax
    call lane_input
    call physics
    call pk_collide
    or al,al
    jz pu_clear
    mov ax,[pre_carz]       ; bounce back to where we were
    mov [carz],ax
    mov ax,[pre_camx]
    mov [camx],ax
    mov word [fracz],0
    mov word [speed],0
    add ax,128              ; lane = nearest lane to the restored position
    mov cl,8
    sar ax,cl
    add al,[lanectr]
    mov [lane],al
    cmp word [hitcool],0
    jne pu_cool
    call do_hit
    mov word [hitcool],70
    jmp pu_cool
pu_clear:
    cmp word [hitcool],0
    je pu_cool
pu_cool:
    cmp word [hitcool],0
    je pu_sens
    dec word [hitcool]
pu_sens:
    call pk_sensor
    ; parked?  Centred in the bay lane and the whole car between the bay lines:
    ; the car is stopped on the spot and the level ends.
    cmp word [camx],0
    jne pu_nopark
    cmp word [carz],BAY_Z0+32
    jl pu_nopark
    cmp word [carz],BAY_Z1-8
    jg pu_nopark
    mov word [speed],0
    mov word [fracz],0
    add word [score],500
    mov byte [endflag],1
    mov word [endtitle],s_parked
    ret
pu_nopark:
pu_tests:
    cmp word [timeleft],0
    jne pu_t2
    mov byte [endflag],2
    mov word [endtitle],s_timeup
    ret
pu_t2:
    cmp word [fuel],0
    jne pu_t3
    mov byte [endflag],3
    mov word [endtitle],s_nofuel
pu_t3:
    ret

run_parking:
    call pk_init
pk_loop:
    xor al,al
    xchg al,[keyedge+K_ESC]
    or al,al
    jnz pk_quit
    call pk_update
    call render_parking
    call vsync
    call flip
    cmp byte [endflag],0
    je pk_loop
    mov si,[endtitle]
    call show_end
    mov al,1
    ret
pk_quit:
    xor al,al
    ret

; ---- data -----------------------------------------------------------------
NPO equ 5
; far car, parked car left of the bay, parked car right of it, two cones
po_x    dw 0,-256,256,-110,110
po_z0   dw 240,65,65,58,58
po_z1   dw 285,110,110,62,62
po_hw   dw 90,90,90,14,14
po_kind db 0,0,0,1,1
po_col  db C_CARRED,C_CARWHITE,C_CARRED,0,0
slot_x  dw -640,-384,-128,128,384,640
sens_thr dw 150,100,70,50,35,20,10,4
by_far    dw 0
by_near   dw 0
pk_ym     dw 0
pk_tmp    dw 0
gapz      dw 0
pre_carz  dw 0
pre_camx  dw 0
hitcool   dw 0
sensor_d  dw 999
s_banner  db 'PARKING ',7,' LEVEL 2',0
s_sensor  db 'SENSOR ',0
s_dot     db '.',0
s_m       db ' m',0
s_parked  db 'PARKED!',0

; ============================================================================
;  MENU (Phase 3) : 1 = highway, 2 = parking, ESC = exit
; ============================================================================
; menu : returns AL = 1, 2, or 0 (exit)
menu:
    call static_state
    call scene_prepare
    call render_highway
    mov word [clipy1],200
    mov ax,22
    mov bx,24
    mov cx,276
    mov dx,118
    mov si,C_LGRAY
    call rect
    mov ax,24
    mov bx,26
    mov cx,272
    mov dx,114
    mov si,C_RING
    call rect
    SETTXT C_ORANGE,2
    mov dx,32
    mov si,s_title
    call putsc
    SETTXT C_WHITE,2
    mov bx,64
    mov dx,62
    mov si,s_opt1
    call puts
    mov bx,64
    mov dx,84
    mov si,s_opt2
    call puts
    SETTXT C_MID,1
    mov dx,110
    mov si,s_help1
    call putsc
    mov dx,120
    mov si,s_help2
    call putsc
    mov dx,130
    mov si,s_help3
    call putsc
    call flip
    call flush_keys
mn_wait:
    call vsync
    xor al,al
    xchg al,[keyedge+K_1]
    or al,al
    jnz mn_one
    xor al,al
    xchg al,[keyedge+K_2]
    or al,al
    jnz mn_two
    xor al,al
    xchg al,[keyedge+K_ESC]
    or al,al
    jz mn_wait
    xor al,al
    ret
mn_one:
    mov al,1
    ret
mn_two:
    mov al,2
    ret

s_title db 'DR. DRIVING LITE',0
s_opt1  db '1  HIGHWAY',0
s_opt2  db '2  PARKING',0
s_help1 db 'UP gas  SPACE brake  DOWN reverse',0
s_help2 db 'LEFT / RIGHT change lane',0
s_help3 db 'ESC: leave level / quit game',0

; ============================================================================
;  PHASE 3 : menu -> highway (Phase 2) or parking (Phase 3) -> menu
; ============================================================================
main:
m3_menu:
    call menu
    cmp al,1
    je m3_hw
    cmp al,2
    je m3_pk
    ret                     ; ESC : leave the game
m3_hw:
    call run_highway
    jmp m3_menu
m3_pk:
    call run_parking
    jmp m3_menu


; ============================================================================
;  DATA  (initialised in the file; a COM program has one segment)
; ============================================================================
bufseg    dw 0
statseg   dw 0
old9off   dw 0
old9seg   dw 0
fontoff   dw 0
fontseg   dw 0
clipy1    dw 200
tcol      db 1
tscale    db 1
tstep     dw 8
numbuf    times 12 db 0
keystate  times 128 db 0
keyedge   times 128 db 0
rowoff    times 200 dw 0
rowz      times 200 dw 0

; scratch used by the drawing code
lw        dw 0
ew        dw 0
xl        dw 0
xr        dw 0
dc_col    dw 0
dc_yb     dw 0
dc_sx     dw 0
dc_w      dw 0
dc_h      dw 0
dc_h8     dw 0
dc_w8     dw 0
dc_x0     dw 0
dc_y0     dw 0

roadcol   dw C_ROAD         ; asphalt colour
zw        dw 0              ; world distance of the road row being drawn
cw        dw 0              ; kerb width

; projection and camera
gamemode  db 0
hz        dw 87             ; horizon row
kproj     dw 7300           ; screen y = hz + kproj / depth
bump      dw 100            ; depth at which the bonnet hides an object
camx      dw 0              ; lateral camera position, 1/256 lane
lane      db 1
lanectr   db 1              ; lane number that sits in the middle
maxlane   db 2
carz      dw 0              ; distance travelled, 0.1 m units
fracz     dw 0
speed     dw 0              ; 8.8 fixed point km/h (negative = reversing)
maxspd    dw 0
score     dw 0
fuel      dw 0
fuelmax   dw FUEL_HW
timeleft  dw 0
timemax   dw TIME_HW
hitflash  dw 0
endflag   db 0

; highway traffic
car_z     times NCARS dw 0
car_x     times NCARS dw 0
car_col   times NCARS db 0
car_pi    times NCARS db 0
tmpzr     times NCARS dw 0

s_time    db 'Time',0
s_kmh     db 'km/h',0
s_fuel    db 'FUEL',0
s_e       db 'E',0
s_f       db 'F',0
s_dist    db 'DIST ',0
s_of      db ' / 1000 m',0
s_score   db 'SCORE ',0
s_crash   db 'CRASH -50',0

; ---- precomputed shape tables (bonnet curve, steering wheel rings) ----
bonnet_dx:
    db 0,32,46,56,65,73,80,86,92,97,103,108,113,117,122,126,130,134,138,142,146,149,153,156
wheel_ow:
    db 9,13,16,18,20,22,24,25,27,28,29,30,32,33,33,34,35,36,37,37,38
    db 39,39,40,40,41,41,42,42,43,43,43,44,44,44,44,45,45,45,45,45,45
    db 45,45,45,46,45,45,45,45,45,45,45,45,45,44,44,44,44,43,43,43,42
wheel_iw:
    db 0,0,0,0,0,0,0,0,8,12,14,16,18,20,21,23,24,25,26,27,28
    db 29,30,30,31,32,32,33,33,34,34,35,35,36,36,36,36,37,37,37,37,37
    db 37,37,37,38,37,37,37,37,37,37,37,37,36,36,36,36,35,35,34,34,33
hub_hw:
    db 0,4,6,7,8,9,10,10,11,11,11,11,12,11,11,11,11,10,10,9,8,7,6,4,0

; ---- colour indexes (palette is programmed in gfx_init) ----
C_BLACK     equ 0
C_WHITE     equ 1
C_SKY       equ 2
C_GRASS     equ 3
C_ROAD      equ 4
C_ORANGE    equ 5
C_ORANGE2   equ 6
C_DASH      equ 7
C_YELLOW    equ 8
C_RED       equ 9
C_GREEN     equ 10
C_BLUE      equ 11
C_TEAL      equ 12
C_CARRED    equ 13
C_CARWHITE  equ 14
C_WINDOW    equ 15
C_LGRAY     equ 16
C_RING      equ 17
C_BAY       equ 18
C_CONE      equ 19
C_BARBG     equ 20
C_SEGOFF    equ 21
C_ASPH      equ 22
C_HEDGE     equ 23
C_TAIL      equ 24
C_HUB       equ 25
C_MID       equ 26
C_ORANGE3   equ 27
C_BLDG1     equ 28
C_BLDG2     equ 29
C_BLDG3     equ 30
C_BLDG4     equ 31
C_WINLIT    equ 32
C_WINBLUE   equ 33
C_BASEBR    equ 34
C_SIDEW     equ 35
C_ROADD     equ 36
C_GREENDK   equ 37
C_HAZDK     equ 38
C_TREE      equ 39
C_FENCE     equ 40
C_DIALF     equ 41
C_TICK      equ 42
C_PANEL     equ 43
C_PANELB    equ 44
C_ARROWDIM  equ 45
C_ARROWHI   equ 46
C_GREENHI   equ 47
C_BTN       equ 48
C_BLDG5     equ 49
C_BLDG6     equ 50
C_WINDARK   equ 51
C_SKYLO     equ 52
C_SKYHI     equ 53
C_PAINT     equ 54
C_ROADL     equ 55
C_FOLIAGE   equ 56
C_DASHL     equ 57
C_LINE      equ 58
C_AWN1      equ 59
C_AWN2      equ 60
C_ROADM     equ 61
C_SEAM      equ 62
C_JOINT     equ 63
C_WINFR     equ 64
C_GLASS     equ 65
C_CURBA     equ 66
C_CURBB     equ 67
C_PIER      equ 68
C_SHADE     equ 69
PALN          equ 70

palette:
    db  0, 0, 0   ; BLACK
    db 63,63,63   ; WHITE
    db 33,50,58   ; SKY
    db 30,42,25   ; GRASS
    db 24,24,26   ; ROAD
    db 58,30, 7   ; ORANGE
    db 63,40,14   ; ORANGE2
    db  9, 9,11   ; DASH
    db 63,52,12   ; YELLOW
    db 58,16,10   ; RED
    db 15,50,22   ; GREEN
    db 11,22,50   ; BLUE
    db  6,37,37   ; TEAL
    db 46,12,12   ; CARRED
    db 58,58,60   ; CARWHITE
    db 10,14,27   ; WINDOW
    db 47,47,50   ; LGRAY
    db  5, 5, 7   ; RING
    db 11,27,20   ; BAY
    db 63,34, 8   ; CONE
    db  5, 5, 5   ; BARBG
    db 10,10, 8   ; SEGOFF
    db 28,28,29   ; ASPH
    db 20,34,22   ; HEDGE
    db 63,12,10   ; TAIL
    db 22,22,25   ; HUB
    db 36,36,38   ; MID
    db 46,24, 5   ; ORANGE3
    db 50,42,32   ; BLDG1
    db 37,40,46   ; BLDG2
    db 52,51,50   ; BLDG3
    db 27,30,37   ; BLDG4
    db 62,57,37   ; WINLIT
    db 22,30,42   ; WINBLUE
    db 27,17,15   ; BASEBR
    db 37,37,38   ; SIDEW
    db 17,17,19   ; ROADD
    db  7,22,12   ; GREENDK
    db 27, 6, 6   ; HAZDK
    db 20,35,22   ; TREE
    db 30,32,30   ; FENCE
    db  4, 4, 5   ; DIALF
    db 58,58,58   ; TICK
    db 15, 9, 4   ; PANEL
    db 52,30, 9   ; PANELB
    db 20,17,16   ; ARROWDIM
    db 63,51,32   ; ARROWHI
    db 17,58,22   ; GREENHI
    db 12,12,15   ; BTN
    db 56,50,40   ; BLDG5
    db 24,26,32   ; BLDG6
    db 17,21,30   ; WINDARK
    db 42,53,60   ; SKYLO
    db 25,40,55   ; SKYHI
    db 58,58,58   ; PAINT
    db 21,21,23   ; ROADL
    db 15,30,17   ; FOLIAGE
    db 14,14,17   ; DASHL
    db 22,19,18   ; LINE
    db 51,15,12   ; AWN1
    db 12,27,42   ; AWN2
    db 19,19,21   ; ROADM
    db 13,13,15   ; SEAM
    db 33,33,35   ; JOINT
    db 60,60,58   ; WINFR
    db 30,40,51   ; GLASS
    db 56,56,57   ; CURBA
    db 49,15,13   ; CURBB
    db 44,37,29   ; PIER
    db 15,13,13   ; SHADE
