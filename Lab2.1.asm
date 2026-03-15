; ISR_example.asm: a) Increments/decrements a sec variable every half second using an ISR for timer 2
                 ; b) Generates a 2kHz square wave at pin P1.1 using an ISR for timer 0
                 ; c) in the 'main' loop it displays the variable incremented/decremented using the ISR 
                 ;    for timer 2 on the LCD.  Also resets it to zero if the 'BOOT' pushbutton connected to P4.5 is pressed.

;Timer 2 = Timer
;Timer 0 = Alarm

$NOLIST
$MODLP51
$LIST

; There is a couple of typos in MODLP51 in the definition of the timer 0/1 reload
; special function registers (SFRs), so:

CLK           EQU 22118400 ; Microcontroller system crystal frequency in Hz
TIMER0_RATE   EQU 4096     ; 2048Hz squarewave (peak amplitude of CEM-1203 speaker)
TIMER0_RELOAD EQU ((65536-(CLK/TIMER0_RATE)))
TIMER2_RATE   EQU 1000     ; 1000Hz, for a timer tick of 1ms
TIMER2_RELOAD EQU ((65536-(CLK/TIMER2_RATE)))

SOUND_OUT     equ P1.1 
ALARM_TOGGLE  equ P2.1
SET_TIME      equ P2.5
SET_HOUR      equ P0.6
SET_MIN       equ P0.3
SET_SEC       equ P0.0
ALARM_LED     equ P2.0

; Reset vector
org 0x0000
    ljmp main

; External interrupt 0 vector (not used in this code)
org 0x0003
	reti

; Timer/Counter 0 overflow interrupt vector
org 0x000B
	ljmp Timer0_ISR

; External interrupt 1 vector (not used in this code)
org 0x0013
	reti

; Timer/Counter 1 overflow interrupt vector (not used in this code)
org 0x001B
	reti

; Serial port receive/transmit interrupt vector (not used in this code)
org 0x0023 
	reti
	
; Timer/Counter 2 overflow interrupt vector
org 0x002B
	ljmp Timer2_ISR

; In the 8051 we can define direct access variables starting at location 0x30 up to location 0x7F
dseg at 0x30
Count1s:        ds 2 ; Used to determine when a second has passed
sec_counter:    ds 1 ; The sec counter incrememted in the ISR and displayed in the main loop
min_counter:    ds 1
hour_counter:   ds 1
meridiem:       ds 1
alarm_hour:     ds 1
alarm_min:      ds 1
alarm_meridiem: ds 1
alarm_offon:    ds 1

; In the 8051 we have variables that are 1-bit in size.  We can use the setb, clr, jb, and jnb
; instructions with these variables.  This is how you define a 1-bit variable:
bseg
second_flag: dbit 1 ; Set to one in the ISR every time 1000 ms had passed

cseg
; These 'equ' must match the hardware wiring
LCD_RS equ P3.2
;LCD_RW equ PX.X ; Not used in this code, connect the pin to GND
LCD_E  equ P3.3
LCD_D4 equ P3.4
LCD_D5 equ P3.5
LCD_D6 equ P3.6
LCD_D7 equ P3.7

$NOLIST
$include(LCD_4bit.inc) ; A library of LCD related functions and utility macros
$LIST

;                     1234567890123456    <- This helps determine the location of the counter
Initial_Message:  db 'Time  xx:xx:xxx ', 0
Second_Message:   db 'Alarm xx:xxx xxx', 0
Toggle_off:       db 'OFF', 0
Toggle_on:        db ' ON', 0

;---------------------------------;
; Routine to initialize the ISR   ;
; for timer 0                     ;
;---------------------------------;
Timer0_Init:
	mov a, TMOD
	anl a, #0xf0 ; Clear the bits for timer 0
	orl a, #0x01 ; Configure timer 0 as 16-timer
	mov TMOD, a
	mov TH0, #high(TIMER0_RELOAD)
	mov TL0, #low(TIMER0_RELOAD)
	; Set autoreload value
	mov RH0, #high(TIMER0_RELOAD)
	mov RL0, #low(TIMER0_RELOAD)
    setb TR0
	ret

;---------------------------------;
; ISR for timer 0.  Set to execute;
; every 1/4096Hz to generate a    ;
; 2048 Hz square wave at pin P1.1 ;
;---------------------------------;
Timer0_ISR:
	;clr TF0  ; According to the data sheet this is done for us already.
	; Connect speaker to P1.1!
    cpl SOUND_OUT
    cpl ALARM_LED
	reti

;---------------------------------;
; Routine to initialize the ISR   ;
; for timer 2                     ;
;---------------------------------;
Timer2_Init:
	mov T2CON, #0 ; Stop timer/counter.  Autoreload mode.
	mov TH2, #high(TIMER2_RELOAD)
	mov TL2, #low(TIMER2_RELOAD)
	; Set the reload value
	mov RCAP2H, #high(TIMER2_RELOAD)
	mov RCAP2L, #low(TIMER2_RELOAD)
	; Init One millisecond interrupt counter.  It is a 16-bit variable made with two 8-bit parts
	clr a
	mov Count1s+0, a
	mov Count1s+1, a
	; Enable the timer and interrupts
    setb ET2  ; Enable timer 2 interrupt
    setb TR2  ; Enable timer 2
	ret

;---------------------------------;
; ISR for timer 2                 ;
;---------------------------------;
Timer2_ISR:
	clr TF2  ; Timer 2 doesn't clear TF2 automatically. Do it in ISR
	cpl P1.0 ; To check the interrupt rate with oscilloscope. It must be precisely a 1 ms pulse.
	
	; The two registers used in the ISR must be saved in the stack
	push acc
	push psw
	
	; Increment the 16-bit one mili second counter
	inc Count1s+0    ; Increment the low 8-bits first
	mov a, Count1s+0 ; If the low 8-bits overflow, then increment high 8-bits
	jnz Inc_Done
	inc Count1s+1

Inc_Done:
	; Check if a second has passed
	mov a, Count1s+0
	cjne a, #low(1000), Timer2_ISR_done ; Warning: this instruction changes the carry flag!
	mov a, Count1s+1
	cjne a, #high(1000), Timer2_ISR_done
	
	; 1 sec have passed.  Set a flag so the main program knows
	setb second_flag ; Let the main program know a second had passed
	cpl TR0 ; Enable/disable timer/counter 0. This line creates a beep-silence-beep-silence sound.
	; Reset to zero the milli-seconds counter, it is a 16-bit variable
	clr a
	mov Count1s+0, a
	mov Count1s+1, a
	
    ; Increment the sec counter
	mov a, sec_counter
	add a, #0x01
	da a ; Decimal adjust instruction.  Check datasheet for more details!
	mov sec_counter, a
    cjne a, #0x60, Timer2_ISR_done
    mov sec_counter, #0x0
    
    ; Incrementing the min counter
    mov a, min_counter
    add a, #0x01
    da a
    mov min_counter, a
    cjne a, #0x60, Timer2_ISR_done
    mov min_counter, #0x0

    ; Incrementing the hour counter
    mov a, hour_counter
    add a, #0x01
    da a
    mov hour_counter, a
    cjne a, #0x13, Timer2_ISR_done
    mov hour_counter, #0x0

    ; changing between AM and PM
    mov a, meridiem
    cjne a, #'A', Change_to_AM 
    mov meridiem, #'P'
	
Timer2_ISR_done:
	pop psw
	pop acc
	reti

Change_to_AM:
    mov meridiem, #'A'
    ljmp Timer2_ISR_done

;---------------------------------;
; Main program. Includes hardware ;
; initialization and 'forever'    ;
; loop.                           ;
;---------------------------------;
main:
	; Initialization
    mov SP, #0x7F
    lcall Timer0_Init
    lcall Timer2_Init
    ; In case you decide to use the pins of P0, configure the port in bidirectional mode:
    mov P0M0, #0
    mov P0M1, #0
    setb EA   ; Enable Global interrupts
    lcall LCD_4BIT
    ; For convenience a few handy macros are included in 'LCD_4bit.inc':
	Set_Cursor(1, 1)
    Send_Constant_String(#Initial_Message)
    Set_Cursor(2,1)
     Send_Constant_String(#Second_Message)
    setb second_flag
	mov sec_counter, #0x00
    mov min_counter, #0x00
    mov hour_counter, #0x00
    mov meridiem, #'A'
    mov alarm_hour, #0x00
    mov alarm_min, #0x00
    mov alarm_meridiem, #'A'
    mov alarm_offon, #0x00
	
	; After initialization the program stays in this 'forever' loop
loop:
	jb SET_TIME, min_alarm  ; if the 'BOOT' button is not pressed skip to loop a
	Wait_Milli_Seconds(#50)	; Debounce delay.  This macro is also in 'LCD_4bit.inc'
	jb SET_TIME, min_alarm  ; if the 'BOOT' button is not pressed skip
	jnb SET_TIME, $		; Wait for button release.  The '$' means: jump to same instruction. REPEATS INSTRUCTION
	; A valid press of the 'BOOT' button has been detected, reset the sec counter.
	; But first stop timer 2 and reset the milli-seconds counter, to resync everything.
	clr TR2                 ; Stop timer 2
	clr a
	mov Count1s+0, a
	mov Count1s+1, a
	ljmp secpress

;checking if alarm time is being configured
min_alarm:

    jb SET_MIN, hour_alarm 
    Wait_Milli_Seconds(#50)
    jb SET_MIN, hour_alarm
    jnb SET_MIN, $
    
    mov a, alarm_min
    add a, #0x01
    da a
    mov alarm_min, a
    cjne a, #0x60, intermediate
    mov alarm_min, #0x0
    ljmp loop_b

intermediate:
    ljmp loop_b

hour_alarm:

    jb SET_HOUR, alarm_check 
    Wait_Milli_Seconds(#50)
    jb SET_HOUR, alarm_check
    jnb SET_HOUR, $
    
    mov a, alarm_hour
    add a, #0x01
    da a
    mov alarm_hour, a
    cjne a, #0x13, intermediate
    mov alarm_hour, #0x0

    mov a, alarm_meridiem
    cjne a,#'A', Change_to_AM3 
    mov alarm_meridiem, #'P'
    ljmp loop_b


Change_to_AM3:
    mov alarm_meridiem, #'A'
    ljmp loop_b

alarm_check:

    jb ALARM_TOGGLE, checktoggle 
    Wait_Milli_Seconds(#50)
    jb ALARM_TOGGLE, checktoggle
    jnb ALARM_TOGGLE, $

    mov a, alarm_offon
    add a, #0x01
    mov alarm_offon, a
    cjne a, #0x02, intermediate2 ;if alarm is being turned on, update clock
    mov alarm_offon, #0x00
    clr ET0
    ljmp loop_b

checktoggle:
    mov a, alarm_offon 
    cjne a, #0, comparetime
    ljmp loop_b

comparetime: ;check if alarm matches the time
    mov a, alarm_meridiem ;compare AM, PM
    cjne a, meridiem, intermediate2

    mov a, alarm_hour
    cjne a, hour_counter, intermediate2

    mov a, alarm_min
    cjne a, min_counter, intermediate2

    setb ET0
    ljmp loop_b

intermediate2:
    ljmp loop_b

secpress: ;see if the sec button is pressed 
    jb SET_SEC, minpress ;if not pressed, check min press
    Wait_Milli_Seconds(#50)
    jb SET_SEC, minpress
    jnb SET_SEC, $
    
    mov a, sec_counter
    add a, #0x01
    da a
    mov sec_counter, a
    cjne a, #0x60, updateclock
    mov sec_counter, #0x0
    ljmp updateclock

minpress:
    jb SET_MIN, hourpress 
    Wait_Milli_Seconds(#50)
    jb SET_MIN, hourpress
    jnb SET_MIN, $
    
    mov a, min_counter
    add a, #0x01
    da a
    mov min_counter, a
    cjne a, #0x60, updateclock
    mov min_counter, #0x0
    ljmp updateclock

hourpress: 
    jb SET_HOUR, starttimer 
    Wait_Milli_Seconds(#50)
    jb SET_HOUR, starttimer
    jnb SET_HOUR, $
    
    mov a, hour_counter
    add a, #0x01
    da a
    mov hour_counter, a
    cjne a, #0x13, updateclock
    mov hour_counter, #0x0

    mov a, meridiem
    cjne a,#'A', Change_to_AM2 
    mov meridiem, #'P'
    ljmp updateclock

Change_to_AM2:
    mov meridiem, #'A'
    ljmp updateclock

starttimer:
    jb SET_TIME, backtosec
    Wait_Milli_Seconds(#50)
    jb SET_TIME, backtosec
    jnb SET_TIME, $

	setb TR2                ; Start timer 2
	ljmp loop_b             ; Display the new value

backtosec:
    ljmp secpress

updateclock:
    clr second_flag ; We clear this flag in the main loop, but it is set in the ISR for timer 2
	Set_Cursor(1, 13)     ; the place in the LCD where we want the sec counter value
	Display_BCD(sec_counter) ; This macro is also in 'LCD_4bit.inc'
    Set_Cursor(1, 10)
    Display_BCD(min_counter)
    Set_Cursor(1, 7)
    Display_BCD(hour_counter)
    Set_Cursor(1, 15)
    Display_char(meridiem)
    ljmp secpress

loop_b:
    clr second_flag ; We clear this flag in the main loop, but it is set in the ISR for timer 2
	Set_Cursor(1, 13)     ; the place in the LCD where we want the sec counter value
	Display_BCD(sec_counter) ; This macro is also in 'LCD_4bit.inc'
    Set_Cursor(1, 10)
    Display_BCD(min_counter)
    Set_Cursor(1, 7)
    Display_BCD(hour_counter)
    Set_Cursor(1, 15)
    Display_char(meridiem)


    ;second line
    Set_Cursor(2, 7)
    Display_BCD(alarm_hour)
    Set_Cursor(2, 10)
    Display_BCD(alarm_min)
    Set_Cursor(2, 12)
    Display_char(alarm_meridiem)
    Set_Cursor(2, 14)
    
    mov a, alarm_offon
    cjne a, #0x00, alarm_on
    Send_Constant_String(#Toggle_off)
    ljmp loop

alarm_on:
    Send_Constant_String(#Toggle_on)
    ljmp loop

END
