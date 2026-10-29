; ---------------------------------------------------------------------------------------------
; Co-op shop (issue #8): two shop turns, P1 then P2, gated on a co-op flag in free WRAM.
; The shop is script op $3A (C0:0ED8 -> C0:64E7); it runs after a death rescue and after a stage.
;   C0:6570  JSR $4601 (fade in) / JSR $6A33 (menu loop)   -> JSL coop_shop
; Flag off (anything but $C0,$02 at $7E1D40): the original two JSRs, reached via JSL; the menu loop is untouched.
; Flag on : P1 turn ("PLAYER 1" label) -> fade -> P2 turn ("PLAYER 2"): P2's life/max/special are
; swapped into $10B6-$10B8 for the turn, so every shop routine (prices, +5 max life, +1 special,
; life refill) acts on P2. Money $10B9 is shared. During P2's turn the menu reads pad 2 OR pad 1.
; WRAM $7E1D40-$7E1D47. Chosen empirically: a pattern written there survived 1800 frames of play in every
; one of the 38 gameplay save states (stage clears, deaths, shops, game over) on v1.1.1; it is only
; overwritten by the full-RAM fill of a reset/new game and in the ending/credits. (Upper WRAM such as
; $7ECF80/$7EF800 has no references but is wiped by the stage loader, so it can't hold P2's stats.)
!CO_FLAG = $7E1D40   ; word: $02C0 = co-op active (power-on WRAM is random, so a 16-bit magic)
!CO_TURN = $7E1D42   ; 2 = P2's shop turn (only read when the flag is on)
!CO_P2   = $7E1D43   ; P2 life, max life, special uses (mirror of $10B6-$10B8)
!CO_SIG  = $7E1D46   ; word: $5AA5 = P2 stats initialised
!C0RTL   = $7E6C     ; C0:7E6D is an RTL (minus 1 for the RTS trick)

macro c0(addr)        ; call a bank-C0 RTS routine from bank FE
    PHK
    PER ?r-1
    PEA !C0RTL
    JML <addr>
?r:
endmacro

org $C06570
    JSL coop_shop
    NOP #2

org $FE8000
coop_shop:             ; A8 X16, display on at brightness 0, NMI on
    PHP
    SEP #$20
    REP #$10
    JSR is_on
    BEQ +
    JMP .solo
+
    LDA #$01 : STA.l !CO_TURN
    JSR p2_init                      ; snapshot before P1 can buy anything
    JSR label_tiles
    LDX #$0000 : JSR label_map      ; "PLAYER 1"
    %c0($C04601)
    %c0($C06A33)
    ; ---- P2's turn
    SEP #$20 : REP #$10
    %c0($C04641)                     ; fade out
    SEP #$20 : REP #$10
    LDA $10B7 : STA $10B6            ; P1 refill as the original does after the shop
    JSR swap
    LDA #$02 : STA.l !CO_TURN
    STZ $0869                        ; cursor back to the first item
    STZ $086A
    JSR blank_on
    LDX #$000C : JSR label_map_raw   ; "PLAYER 2"
    %c0($C069AC)                     ; description: message 0 for item 0
    REP #$20
    LDA.l $C07170 : TAX
    SEP #$20
    %c0($C069BF)
    SEP #$20 : REP #$10
    LDX #$3A20 : STX $0000
    LDX #$0140 : STX $0002
    LDX #$F000 : STX $0004
    LDA #$7F : STA $0028
    %c0($C06A02)
    SEP #$20 : REP #$10
    JSR blank_off
    %c0($C0675D)                     ; cursor box
    %c0($C06D50)                     ; money / life / special / prices (waits for NMI)
    %c0($C04601)
    JSR coop_loop                    ; P2's menu: pad 2 OR pad 1
    SEP #$20 : REP #$10
    LDA $10B7 : STA $10B6            ; refill P2 too
    JSR swap
    LDA #$00 : STA.l !CO_TURN
    PLP
    RTL
.solo:
    %c0($C04601)
    %c0($C06A33)
    PLP
    RTL

coop_loop:             ; copy of the C0:6A33 menu loop; only the pad read differs (pad 2 | pad 1).
    PHP                ; (A copy instead of a hook in 6A33, because that loop is also used outside
    SEP #$20           ;  the shop and must keep its exact cycle timing when co-op is off.)
    STZ $00C5
    LDA #$05 : STA $00C6
    LDA #$01 : STA $00C4
    REP #$20
.poll:
    LDA $0082
    ORA $086E           ; pad 2 ($421A/B), same layout as $0082/$0083
    AND #$8003
    BIT #$8000 : BNE .conf
    BIT #$0001 : BNE .right
    BIT #$0002 : BNE .left
    BRA .poll
.wait8:
    SEP #$20
    LDA #$08 : STA $082F
    %c0($C002E4)
    STZ $082F
    REP #$20
    BRA .poll
.conf:
    REP #$20
    %c0($C06B7D)
    CMP #$0000 : BNE .exit
    SEP #$20
    LDA #$0F : STA $082F
    %c0($C002E4)
    STZ $082F
    REP #$20
    BRA .wait8
.right:
    %c0($C06A99)
    BRA .wait8
.left:
    %c0($C06AE0)
    BRA .wait8
.exit:
    SEP #$20
    STZ $00C4
    PLP
    RTS

is_on:                 ; Z=1 when co-op active
    REP #$20
    LDA.l !CO_FLAG
    CMP #$02C0
    SEP #$20
    RTS

p2_init:               ; first co-op shop: P2 starts with P1's stats
    REP #$20
    LDA.l !CO_SIG
    CMP #$5AA5
    SEP #$20
    BEQ +
    LDA $10B6 : STA.l !CO_P2
    LDA $10B7 : STA.l !CO_P2+1
    LDA $10B8 : STA.l !CO_P2+2
    REP #$20 : LDA #$5AA5 : STA.l !CO_SIG : SEP #$20
+   RTS

swap:                  ; $10B6-$10B8 <-> P2 block
    LDX #$0000
-   LDA $10B6,x : PHA
    LDA.l !CO_P2,x : STA $10B6,x
    PLA : STA.l !CO_P2,x
    INX : CPX #$0003 : BNE -
    RTS

blank_on:              ; NMI off + forced blank so VRAM can be written
    LDA #$00 : STA $4200
    LDA #$80 : STA $2100
    RTS
blank_off:             ; back to how the shop left it: brightness 0, NMI + auto-joypad on
    LDA #$00 : STA $2100
    LDA #$81 : STA $4200
    RTS

label_tiles:           ; 6 cells (PLAYER 1, PLAYER 2) -> BG tiles $100-$117 (VRAM word $1800, unused in the EN shop)
    JSR blank_on
    LDA #$80 : STA $2115
    LDX #$1800 : STX $2116
    LDA #$01 : STA $4340
    LDA #$18 : STA $4341
    LDX.w #coop_lbl&$FFFF : STX $4342
    LDA.b #(coop_lbl>>16)&$FF : STA $4344
    LDX #$0180 : STX $4345
    LDA #$10 : STA $420B
    JSR blank_off
    RTS

label_map:             ; X = 0 (P1) or 12 (P2): first tile offset
    JSR blank_on
    JSR label_map_raw
    JSR blank_off
    RTS
label_map_raw:         ; text layer map $3800, rows 22-23, cols 13-18 (centred under the description); X = tile offset
    LDA #$80 : STA $2115
    REP #$20
    LDA #$3ACD : STA $2116          ; row 22, col 13 (centred, below the description)
    TXA : CLC : ADC #$2100          ; tile $100+X, priority bit as the other shop text
    JSR .cells
    LDA #$3AED : STA $2116          ; row 23
    TXA : CLC : ADC #$2102
    JSR .cells
    SEP #$20
    RTS
.cells:                ; A16 = first tile word; writes 3 cells (tl,tr per cell)
    LDY #$0003
-   STA $2118 : INC A : STA $2118 : CLC : ADC #$0003
    DEY : BNE -
    RTS

coop_lbl:
    incbin "../build/gen/coop_label.bin"
