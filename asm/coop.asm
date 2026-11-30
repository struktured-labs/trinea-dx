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
; Primary block $7F80F0-F7 (never written by the game, but wiped with the rest of $7F8000 by a few
; scene loaders: new game, game over, h2/mib); backup $7E1D40-47 (survives those, but the field
; reuses it in some stages). coop_sync keeps them equal while both are intact and rebuilds a lost one.
!CO_FLAG = $7F80F0   ; word: $02C0 = co-op active (power-on WRAM is random, so a 16-bit magic)
!CO_TURN = $7F80F2   ; 2 = P2's shop turn (only read when the flag is on)
!CO_P2   = $7F80F3   ; P2 life, max life, special uses (mirror of $10B6-$10B8)
!CO_SIG  = $7F80F6   ; word: $5AA5 = P2 stats initialised
!CB_FLAG = $7E1D40   ; backup copy, same layout
!CB_SIG  = $7E1D46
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

coop_sync:             ; any size in, A/X/Y and P preserved (D/DB not used)
    PHP : REP #$30 : PHA : PHX
    LDA.l !CO_FLAG : CMP #$02C0 : BNE .p0
    LDA.l !CO_SIG : CMP #$5AA5 : BNE .p0
    LDA.l !CB_FLAG : CMP #$02C0 : BNE .x       ; backup taken over by the game: leave it alone
    LDX #$0006
-   LDA.l !CO_FLAG,x : STA.l !CB_FLAG,x : DEX : DEX : BPL -
    BRA .x
.p0:                   ; primary lost (or new): rebuild it from an intact backup
    LDA.l !CB_FLAG : CMP #$02C0 : BNE .x
    LDX #$0006
-   LDA.l !CB_FLAG,x : STA.l !CO_FLAG,x : DEX : DEX : BPL -
.x: PLX : PLA : PLP
    RTS

is_on:                 ; Z=1 when co-op active. Flag off: no stack writes (the game reads stale stack)
    REP #$20
    LDA.l !CO_FLAG : CMP #$02C0 : BEQ .s
    LDA.l !CB_FLAG : CMP #$02C0 : BNE .r
.s: JSR coop_sync
    LDA.l !CO_FLAG : CMP #$02C0
.r: SEP #$20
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

; =============================================================================================
; Co-op Milestone 1: player 2 on the field (movement, drawing, leash, HP readout). Flag-gated.
; Hook: C0:90D5 (per-tick sprite build: 92B9 clear -> 90E5 hero object -> BD27 sprite list)
;   JSR $BD27 / SEP #$20  ->  JSL p2_field / NOP.   Flag off: BD27 is called and nothing else.
; P2 = same hero, palette $8C in a free OBJ palette (7/6/5, tracker $1DEF+p == 0), else P1's palette 4.
; Frames: hero animation tables (CE:), DMA'd through NMI queue slots 1-3 into tiles
;   $188/$18A/$18C/$18E/$16C/$16E (proven unreferenced in 21 states x 6000 random-input frames).
; State: 7F:8010-802F (never written by the game in any tested state; wiped by stage loads -> respawn).
; =============================================================================================
; P2 vars live at $7FF100-$7FF19F: never non-zero in 50 old+fresh states x 240 f of play on v1.2.2. (Up to 9bb8f41 they were at
; $7F8010-$7F809F, inside a tilemap buffer the game builds at $7F8000: 9bb8f41's HLAST/HACC at $7F8088+ overwrote its entries.)
!P2X   = $7FF110
!P2Y   = $7FF112
!P2FAC = $7FF114
!P2ANM = $7FF116
!P2IDX = $7FF118
!P2TMR = $7FF11A
!P2DX  = $7FF11C
!P2DY  = $7FF11E
!P2SIG = $7FF120      ; $A55A = spawned
!P2PAL = $7FF122      ; OBJ palette in use (4..7)
!P2SRC = $7FF124      ; 24-bit frame source
!P2DRT = $7FF128      ; frame DMA pending
!P2T0  = $7FF12A      ; scratch
!P2T1  = $7FF12C
!P2T2  = $7FF12E
!S     = $7FF140      ; scratch $7FF140-$7FF15F
!T     = $7FF160      ; scratch $7FF160-$7FF16F
!SPD   = $7FF130
!PADOFF = "NOP : NOP"   ; 24 mc (= 68 - 44: the off path only has to stay == v1.2.2 mod 44, the NMI-wait spin period; shorter = smaller NMI window)
!P2HID = $7FF132      ; ticks the hero has been hidden
!INS   = $7FF134      ; OAM insert offset for p2_put ($FFFF = append)
!ATK   = $7FF136      ; P2 swing frames left
!PPAD  = $7FF138      ; P2 pad byte last tick (edge detect)
!INV   = $7FF13A      ; P2 invulnerability ticks
!P2HSEL = $7FF13C     ; RAM override of P2's hero (1 Hornisse, 2 Sara, 3 Ryo; 0 = use the ROM param)
!P2HERO = $7FF13E     ; P2's hero in use (resolved at spawn, never equal to P1's $1430)
!P2FT   = $7FF170     ; P2's frame table (CE: offset, from CE:(h-1)*4)
!P2AL   = $7FF172     ; P2's anim list (CE:(h-1)*4+2)
!P2HO   = $7FF174     ; (h-1): index into the per-hero tables
!DOWN   = $7FF176     ; P2 downed: ticks left until auto-revive (0 = up)
!DOWNT  = 300         ; ~20 s at the normal 4-frame tick
!REVR   = $0018       ; P1 within 24 px (both axes) of downed P2 revives it
!P1LX   = $7FF180     ; P1 x/y at the previous co-op tick (room-change detection)
!P1LY   = $7FF182
!HLAST  = $7FF188     ; 7 bytes: refund-mode slots, HP at the last tick
!HACC   = $7FF190     ; 7 bytes: refund-mode slots, HP lost not yet refunded (mod 3)
!BHIT   = $7FF1A0     ; P2's current swing already hit the boss
!BADJ   = $7FF1A2     ; 2 bytes: pending boss hit in hitbox 0/1 already cut to 2/3
!ATKW   = $7FF1A6     ; frames since P2's last swing began (cap 255)
!NMIL   = $7FF1A8     ; NMI counter at the last co-op tick
!SPPAD  = $7FF1AA     ; pad-2 X last tick
!SPT    = $7FF1AC     ; P2 special: ticks until the blast (0 = none)
!HDM    = $7FF1AE     ; damage for p2_hitenemy2
!SPDLY  = 16          ; ticks between pad-2 X and the blast
!BM     = 12          ; px margin around the phase-2 boss collision rect for P2's swing centre
!BACC   = $7FF1A4     ; 2 bytes: boss damage carry (mod 3) per hitbox
!HPMK   = $7FF178     ; 7 bytes: enemy slot n already HP-scaled for co-op (cleared when the slot empties)

; Field frame end (C0:90CF, only called by the field loops) posts the frame command $32 to the
; NMI wait: LDA #$32 : JMP $8D77. We take over those 5 bytes, so the credits, ending and every other
; scene keep the untouched C0:8D77 wait. Timing contract (flag off == v1.1.1, bit for bit):
;  * p2_fw replays 8D77's prologue, then exits into C0:031E, a byte-identical copy of the vanilla spin
;    (LDA $0084 : BNE : PLP : RTS), so every cycle after the NMI is the same as vanilla;
;  * the flag-off path is padded to a whole number of spin periods, so the NMI lands on the same
;    loop phase. Padding found by sweep (m3/); verified with fin/soak/off. Don't edit this path.
!C0SPIN = $C0031E
org $C090DF
    JML p2_fw
    NOP

org $FE8FF0
coop_p2hero: db $00    ; ROM param FE:8FF0 = P2's hero: 0 auto (the next hero after P1: Hornisse->Sara->Ryo->Hornisse),
                       ; 1 Hornisse, 2 Sara, 3 Ryo. If it names P1's own hero, auto is used. RAM $7FF13C overrides it.

org $FE9000
p2_fw:                 ; A8. Stack: 90CF's caller return
    LDA #$32
    PHP
    SEP #$20
    STA $0084
    LDA $01CC : AND #$80 : BNE .blank
    LDA.l !CO_FLAG+1 : CMP #$02 : BEQ p2_cand   ; 8-bit pre-tests: keep the off path short
    LDA.l !CB_FLAG+1 : CMP #$02 : BEQ p2_cand
    LDA.l $00421B : AND #$10 : BNE p2_join        ; pad 2 Start (JOY2H; $086E is reused as a variable in some stages)
    !PADOFF
    JML !C0SPIN
.blank:
    JML $C08D8B
p2_join: BRL p2_join2
p2_cand:
    REP #$20
    LDA 2,s            ; 90CF's caller (C0:800C jumps in from elsewhere; skip it)
    CMP #$80A5 : BEQ +
    CMP #$80D4 : BEQ +
    CMP #$8453 : BEQ +
    BRA p2_no
+   JSR coop_sync
    REP #$20
    LDA.l !CO_FLAG : CMP #$02C0 : BNE p2_no
    LDA.l !CO_SIG : CMP #$5AA5 : BEQ p2_field
p2_no:
    SEP #$20
    JML !C0SPIN
p2_join2:               ; pad 2 pressed Start on the field with co-op off: turn co-op on, P2 = P1's stats
    LDA $00F0 : BEQ + : BRL p2_no
+   LDA.l $00421B : AND #$20 : BEQ + : BRL p2_no      ; Select+Start is "leave": don't rejoin while it's held
+                         ; not in the attract demo
    REP #$20
    LDA 2,s
    CMP #$80A5 : BEQ +
    CMP #$80D4 : BEQ +
    CMP #$8453 : BEQ +
    BRL p2_no
+   SEP #$20
    LDA $10B7 : STA.l !CO_P2 : STA.l !CO_P2+1     ; full life
    LDA $10B8 : STA.l !CO_P2+2
    LDA #$00 : STA.l !CO_TURN
    REP #$20
    LDA #$02C0 : STA.l !CO_FLAG
    LDA #$5AA5 : STA.l !CO_SIG
    LDA #$0000 : STA.l !P2SIG : STA.l !DOWN       ; spawn next to P1
    LDX #$0006
-   LDA.l !CO_FLAG,x : STA.l !CB_FLAG,x : DEX : DEX : BPL -
    BRL p2_cand
p2_field:
    SEP #$20
    LDA $0084 : BNE +  ; NMI already took this frame (tiny race): just leave
    JML !C0SPIN
+   STZ $0084          ; hold the frame back until P2 is in the OAM buffer
.on:
    REP #$30
    PHB
    PHD
    LDA #$1400
    TCD
    SEP #$20
    LDA #$7E
    PHA
    PLB
    LDX #$0000             ; hero drawn this tick? (an OAM entry using tile $100)
-   LDA $2002,x : BNE +
    LDA $2003,x : LSR : BCC +
    LDA $2001,x : CMP #$E0 : BCC .vis
+   INX #4 : CPX #$0200 : BCC -
    BRA .hide
.vis:
    LDA #$00 : STA.l !P2HID
-   LDA $2003,x : AND #$0F : CMP #$09 : BNE +     ; skip P1's run of entries: P2 goes right after,
    LDA $2001,x : CMP #$E0 : BCS +                ; i.e. above every enemy/effect sprite
    INX #4 : CPX #$0200 : BCC -
+   REP #$20 : TXA : STA.l !INS
    JSR p2_tick
    JSR p2_combat
    JSR p2_draw
    LDA #$0050 : STA.l !INS        ; HUD readout: entry 20, among the HUD sprites
    JSR p2_hud
    JSR p2_cam
    JSR p2_hpscale
    JSR p2_boss
    JSR p2_bhurt
    LDA #$FFFF : STA.l !INS
    BRA .done
.left:
    BRA .done
.hide:                     ; hero not drawn: hit blink (short) or room change/cutscene (long)
    LDA.l !P2HID : INC : STA.l !P2HID
    CMP #$10 : BCC .done
    REP #$20
    LDA #$0000 : STA.l !P2SIG   ; respawn next to P1 when the hero reappears
    STA.l !HPMK : STA.l !HPMK+2 : STA.l !HPMK+4 : STA.l !HPMK+6   ; new room: rescan enemy slots
    STA.l !DOWN                 ; downed P2 comes back up after a room change / rescue cutscene
.done:
    REP #$30
    PLD
    PLB
.out:
    SEP #$20
    LDA #$32 : STA $0084
    JML !C0SPIN

; ---- spawn / palette -----------------------------------------------------------------------
p2_spawn:              ; A16 X16
    LDA $0815 : CLC : ADC #$0010 : STA.l !P2X
    LDA $0817 : STA.l !P2Y
    LDA #$0005 : STA.l !P2FAC
    LDA #$FFFF : STA.l !P2ANM
    LDA #$0000 : STA.l !P2TMR : STA.l !P2IDX : STA.l !P2DX : STA.l !P2DY
    LDA #$0000 : STA.l !ATK
    LDA #$00C0 : STA.l !PPAD      ; a held button must be released first
    LDA #$A55A : STA.l !P2SIG
    LDA.l !DOWN : BNE +
    SEP #$20
    LDA.l !CO_P2 : BNE ++
    LDA.l !CO_P2+1 : LSR : BNE +++ : INC
+++ STA.l !CO_P2
++  REP #$20
+   JSR p2_hero
    JSR p2_palpick
    RTS

p2_hero:               ; A16 X16: resolve P2's hero and its CE tables
    LDA.l !P2HSEL : AND #$00FF : BNE +
    LDA.l coop_p2hero : AND #$00FF
+   CMP #$0004 : BCS .auto
    CMP #$0000 : BEQ .auto
    STA !T+$00
    LDA $1430 : AND #$00FF : CMP !T+$00 : BEQ .auto   ; same as P1: take the next one
    LDA !T+$00 : BRA .got
.auto:
    LDA $1430 : AND #$00FF : CMP #$0003 : BCC + : LDA #$0000
+   INC
.got:
    STA.l !P2HERO
    DEC : STA.l !P2HO
    ASL #2 : TAX
    LDA.l $CE0000,x : STA.l !P2FT
    LDA.l $CE0002,x : STA.l !P2AL
    RTS

p2_palpick:            ; choose a free OBJ palette 7,6,5 and load $8C into it
    SEP #$20
    LDX #$0007
-   LDA $1DEF,x
    BEQ .got
    DEX
    CPX #$0004
    BNE -
    LDA #$04 : STA.l !P2PAL       ; none free: share P1's palette
    REP #$20
    RTS
.got:
    TXA : STA.l !P2PAL
    ASL #4 : ORA #$80 : STA $28   ; CGADD = 128 + 16p
    REP #$20                      ; the hero's own OBJ palette, as C0:9048 picks it for P1
    LDA.l !P2HERO : AND #$00FF : CMP #$0001 : BNE .tab
    PHB : PEA $0000 : PLB : PLB
    %c0($C0907B)                  ; Hornisse: armour-dependent ($90/$92/.../$BF)
    PLB
    BRA .pal
.tab:
    ASL : TAX : LDA.l $C090C7,x   ; Sara $8D, Ryo $93
.pal:
    SEP #$20
    STA $29
    LDX #$0020 : STX $2B
    PHX
    LDA $01CC : AND #$80 : BNE .blank
    PHB : LDA #$00 : PHA : PLB
    LDA #$35
    %c0($C08D77)
    PLB
    BRA .done
.blank:
    PHB : LDA #$00 : PHA : PLB
    %c0($C08EC5)
    PLB
.done:
    PLX
    SEP #$20
    LDA.l !P2PAL : REP #$20 : AND #$00FF : TAX : SEP #$20
    LDA #$00 : STA $1DEF,x        ; leave the slot marked free for the game; we watch it
    REP #$20
    RTS

; ---- per tick: movement, collision, leash, animation ---------------------------------------
p2_tick:
    REP #$30
    LDA.l $00421A : XBA : AND #$0030 : CMP #$0030 : BNE +   ; pad 2 Select+Start: P2 leaves (co-op off until Start again)
    LDA.l !CB_FLAG : CMP #$02C0 : BNE ++         ; the backup only if it's still ours (the field reuses $1D40)
    LDA #$0000 : STA.l !CB_FLAG
++  LDA #$0000 : STA.l !CO_FLAG : STA.l !P2SIG : STA.l !DOWN
    PLA                            ; drop p2_tick's return: skip combat/draw this frame
    BRL p2_field_left
+
    LDA $0815 : SEC : SBC.l !P1LX : BPL + : EOR #$FFFF : INC   ; P1 jumped > 48 px since last tick (room exit,
+   CMP #$0030 : BCS .jump                                     ; warp): P2 respawns next to P1, back up
    LDA $0817 : SEC : SBC.l !P1LY : BPL + : EOR #$FFFF : INC
+   CMP #$0030 : BCC .nojump
.jump:
    LDA #$0000 : STA.l !P2SIG : STA.l !DOWN
    STA.l !HPMK : STA.l !HPMK+2 : STA.l !HPMK+4 : STA.l !HPMK+6
.nojump:
    LDA $0815 : STA.l !P1LX
    LDA $0817 : STA.l !P1LY
    LDA.l !P2SIG : CMP #$A55A : BEQ +
    JSR p2_spawn
+   SEP #$20               ; palette stolen by the game? pick again
    LDA.l !P2PAL : CMP #$04 : BEQ +
    REP #$20 : AND #$00FF : TAX : SEP #$20
    LDA $1DEF,x : BEQ +
    JSR p2_palpick
+   REP #$30
    LDA.l !DOWN : BEQ .up
    JSR p2_downed
    BCC .up                        ; revived this tick
    LDA.l !P2FAC : AND #$000F : CMP #$0009 : BCC + : LDA #$0005
+   STA.l !P2T2                    ; hold the facing's frame
    LDA #$0001 : STA !T+$04
    BRL .leash
.up:
    LDA.l !ATK : BEQ +
    LDA.l !P2HO : TAX : LDA.l p2_atkbase,x : AND #$00FF : STA !T+$06
    LDA.l !P2FAC : AND #$000F : TAX : LDA.l p2_atkanim,x : AND #$00FF : CLC : ADC !T+$06 : STA.l !P2T2   ; hero's B anims
    LDA #$0000 : STA !T+$04
    BRL .leash
+   LDA $0825 : AND #$00FF : STA !SPD           ; P1's step now (4, or 8 for Ryo; halved on slow ground)
    LDA $0827 : AND #$00FF : STA !T+$06           ; P1's base step
    LDA.l !P2HO : TAX : LDA.l p2_step,x : AND #$00FF   ; P2's base step
    CMP !T+$06 : BEQ ++ : BCC +
    LDA !SPD : ASL : STA !SPD : BRA ++                            ; P2 Ryo, P1 4 px hero: double
+   LDA !SPD : LSR : STA !SPD                                  ; P2 4 px hero, P1 Ryo: halve
++
    LDA.l $00421A : XBA : AND #$000F
    TAX
    LDA.l p2_dirtab,x : AND #$00FF
    BNE + : BRL .idle
+
    STA.l !P2FAC
    STA.l !P2T2            ; anim id = facing
    LDA #$0000 : STA !T+$04
    ; X axis
    LDA.l p2_dxtab,x : AND #$00FF : BEQ .noX
    CMP #$0080 : BCC +
    LDA.l !P2X : SEC : SBC !SPD : BMI .noX : BRA ++
+   LDA.l !P2X : CLC : ADC !SPD : CMP $080D : BCS .noX
++  STA.l !P2T0
    LDA.l !P2Y : STA.l !P2T1
    JSR p2_blocked : BCS .noX
    LDA.l !P2T0 : STA.l !P2X
.noX:
    LDA.l $00421A : XBA : AND #$000F : TAX
    LDA.l p2_dytab,x : AND #$00FF : BEQ .noY
    CMP #$0080 : BCC +
    LDA.l !P2Y : SEC : SBC !SPD : BMI .noY : BRA ++
+   LDA.l !P2Y : CLC : ADC !SPD : CMP $080F : BCS .noY
++  STA.l !P2T1
    LDA.l !P2X : STA.l !P2T0
    JSR p2_blocked : BCS .noY
    LDA.l !P2T1 : STA.l !P2Y
.noY:
    BRA .leash
.idle:                     ; standing: hold the current frame of the facing's walk cycle
    LDA.l !P2FAC : STA.l !P2T2
    LDA #$0001 : STA !T+$04
.leash:                    ; keep P2 on P1's screen: x in cam..cam+224, y in cam..cam+176
    LDA.l !P2X : STA !T+$00 : LDA.l !P2Y : STA !T+$02
    LDA $0069 : CMP.l !P2X : BCC + : BEQ + : STA.l !P2X
+   CLC : ADC #$00E0 : CMP.l !P2X : BCS + : STA.l !P2X
+   LDA $0067 : CMP.l !P2Y : BCC + : BEQ + : STA.l !P2Y
+   CLC : ADC #$00B0 : CMP.l !P2Y : BCS + : STA.l !P2Y
+   LDA.l !P2X : CMP !T+$00 : BNE + : LDA.l !P2Y : CMP !T+$02 : BEQ .lok
+   LDA.l !P2X : STA.l !P2T0 : LDA.l !P2Y : STA.l !P2T1   ; screen edge pushed P2: into a wall?
    JSR p2_blocked : BCC .lok
    LDA $0815 : STA.l !P2X : LDA $0817 : STA.l !P2Y        ; then regroup on P1
.lok:
    JSR p2_anim
    RTS

p2_downed:             ; A16 X16. C=1 still down, C=0 revived now (half life, 2 s invulnerable)
    DEC : STA.l !DOWN : BEQ .rev
    LDA $0815 : SEC : SBC.l !P2X : JSR p2_abs : CMP #!REVR : BCS .still
    LDA $0817 : SEC : SBC.l !P2Y : JSR p2_abs : CMP #!REVR : BCS .still
.rev:
    LDA #$0000 : STA.l !DOWN
    SEP #$20
    LDA.l !CO_P2+1 : LSR : BNE + : INC
+   STA.l !CO_P2
    REP #$20
    LDA #$0078 : STA.l !INV
    CLC
    RTS
.still:
    SEC
    RTS

; [P2T0,P2T1] = candidate x,y. Foot box x..x+31, y+32..y+47 against the 8px wall grid at 7F:D000.
p2_blocked:            ; C=1 blocked. A16 X16
    LDA.l !P2T1 : CLC : ADC #$0020 : STA !S+$F0      ; y0 (scratch $14F0.. in DP $1400)
    CLC : ADC #$000F : STA !S+$F2                    ; y1
    LDA.l !P2T0 : STA !S+$F4                         ; x0
    CLC : ADC #$001F : STA !S+$F6                    ; x1
    LDA !S+$F0 : AND #$FFF8 : STA !S+$F8              ; y cursor
.yl:
    LDA !S+$F4 : AND #$FFF8 : STA !S+$FA              ; x cursor
.xl:
    SEP #$20 : LDA $007B : REP #$20 : AND #$00FF : BNE .h
    LDA !S+$F8 : ASL #2 : STA !S+$FC                  ; (y&~7)*4
    LDA !S+$FA : LSR #3 : BRA .c
.h: LDA !S+$FA : ASL #2 : STA !S+$FC                  ; (x&~7)*4
    LDA !S+$F8 : LSR #3
.c: CLC : ADC !S+$FC : TAX
    LDA.l $7FD000,x : AND #$00FF : BNE .blk
    LDA !S+$FA : CLC : ADC #$0008 : STA !S+$FA
    CMP !S+$F6 : BCC .xl : BEQ .xl
    LDA !S+$F8 : CLC : ADC #$0008 : STA !S+$F8
    CMP !S+$F2 : BCC .yl : BEQ .yl
    CLC
    RTS
.blk:
    SEC
    RTS

p2_anim:               ; A16 X16. P2T2 = wanted anim id
    LDA.l !P2T2 : CMP.l !P2ANM : BEQ .run
    STA.l !P2ANM
    LDA #$0000 : STA.l !P2IDX : STA.l !P2TMR
    BRA .next
.run:
    LDA !T+$04 : BEQ + : RTS
+
    LDA.l !P2TMR : BEQ .next
    DEC : STA.l !P2TMR
    RTS
.next:
    JSR p2_script          ; X = entry address in CE
    LDA.l $CE0000,x : AND #$00FF : BNE .ok
    LDA #$0000 : STA.l !P2IDX       ; end: loop
    JSR p2_script
    LDA.l $CE0000,x : AND #$00FF : BNE .ok
    RTS
.ok:
    DEC : STA.l !P2TMR
    LDA.l $CE0002,x : AND #$00FF : CMP #$0080 : BCC + : ORA #$FF00
+   STA.l !P2DX
    LDA.l $CE0003,x : AND #$00FF : CMP #$0080 : BCC + : ORA #$FF00
+   STA.l !P2DY
    LDA.l $CE0001,x : AND #$00FF : STA !S+$FC
    ASL : CLC : ADC !S+$FC : CLC : ADC.l !P2FT : TAX    ; P2 hero's frameTable + frame*3
    LDA.l $CE0000,x : STA.l !P2SRC
    LDA.l $CE0002,x : AND #$00FF : STA.l !P2SRC+2
    LDA #$0001 : STA.l !P2DRT
    LDA.l !P2IDX : INC : STA.l !P2IDX
    RTS

p2_script:             ; X = CE address of current entry
    LDA.l !P2AL : STA !S+$FC                         ; P2 hero's anim list
    LDA.l !P2ANM : ASL : CLC : ADC !S+$FC : TAX
    LDA.l $CE0000,x : STA !S+$FC                     ; script
    LDA.l !P2IDX : ASL #2 : CLC : ADC !S+$FC : TAX
    RTS

; ---- combat (Milestone 2) ----------------------------------------------------------------
; Runs in the NMI wait like everything else here, after the game finished its own frame.
; Enemies: X = $1808 + n*$49, n = 0..6 (+$45 slot id, +$1F HP, +$40 bit0 dying, +4/+6 world xy,
; +$23 contact damage). Same damage path as the hero's sword (C1:43E1): E7:030E / E7:0349.
p2_combat:
    REP #$30
    LDA.l !DOWN : BEQ + : RTS      ; downed: no attack, no damage
+
    ; ---- P2 special (prototype): pad-2 X, one of P2's special uses (!CO_P2+2). P1's specials (C0:9AF2 / BAA8 / D096,
    ; one per hero) are long hero-state animations bound to P1's own state, sprite and position, ending in one
    ; screen-wide hit of $32 on every enemy; they cannot be run for P2. Here: the use is spent, P2 is invulnerable,
    ; and !SPDLY ticks later every live enemy takes the same $32 through the game's own hit/kill routines.
    LDA.l $00421A : AND #$0040 : STA !T+$0A        ; JOY2L bit 6 = X
    LDA.l !SPPAD : EOR #$FFFF : AND !T+$0A : STA !T+$0C
    LDA !T+$0A : STA.l !SPPAD
    LDA.l !SPT : BEQ .nosp
    DEC : STA.l !SPT : BNE .spx
    JSR p2_special
    BRA .spx
.nosp:
    LDA !T+$0C : BEQ .spx
    LDA.l !ATK : BNE .spx
    SEP #$20
    LDA.l !CO_P2+2 : BEQ .sp8
    DEC : STA.l !CO_P2+2 : STA.l !CB_FLAG+5
    REP #$20
    LDA.w #!SPDLY : STA.l !SPT
    LDA.w #!SPDLY+30 : STA.l !INV
.sp8:
    REP #$20
.spx:
    LDA.l $00421A : XBA : AND #$00C0 : STA !T+$00   ; pad 2: B / Y (JOY2H)
    LDA.l !PPAD : EOR #$FFFF : AND !T+$00 : STA !T+$02
    LDA !T+$00 : STA.l !PPAD
    LDA $149A : AND #$00FF : STA !T+$08            ; !ATKW = frames (NMI counter $149A) since P2's last swing began, capped at 255
    SEC : SBC.l !NMIL : AND #$00FF : CLC : ADC.l !ATKW
    CMP #$0100 : BCC + : LDA #$00FF
+   STA.l !ATKW
    LDA !T+$08 : STA.l !NMIL
    LDA.l !ATK : BNE .run
    LDA !T+$02 : BEQ .hurt
    LDA.l !P2HO : TAX : LDA.l p2_atkcyc,x : AND #$00FF : STA !T+$08
    LDA.l !ATKW : CMP !T+$08 : BCS .go             ; no faster than P1's own swing cycle (frames)
    LDA #$0000 : STA.l !PPAD : BRA .hurt           ; too soon: keep the press (re-read as new next tick while held)
.go:
    LDA #$0000 : STA.l !ATKW
    LDA.l !P2HO : TAX : LDA.l p2_atklen,x : AND #$00FF : STA.l !ATK
.run:
    DEC : STA.l !ATK
    STA !T+$06
    LDA.l !P2HO : TAX : LDA.l p2_atkhit,x : AND #$00FF
    CMP !T+$06 : BNE .hurt
    JSR p2_swing
.hurt:
    JSR p2_hurt
    REP #$30
    RTS

p2_abs:                ; A16: A = |A|
    BPL + : EOR #$FFFF : INC
+   RTS

p2_swing:
    REP #$30
    LDA.l !P2HO : ASL #5 : STA !T+$06                                  ; hero * 32
    LDA.l !P2FAC : AND #$000F : ASL : CLC : ADC !T+$06 : TAX
    LDA.l !P2X : CLC : ADC #$0010 : CLC : ADC.l p2_afx,x : STA !T+$00   ; swing centre x
    LDA.l !P2Y : CLC : ADC #$001C : CLC : ADC.l p2_afy,x : STA !T+$02   ; swing centre y
    LDX #$1808
.e: SEP #$20
    LDA $0045,x : BEQ .nx
    LDA $001F,x : BEQ .nx : CMP #$FF : BEQ .nx
    LDA $0040,x : AND #$01 : BNE .nx
    REP #$20
    LDA $0004,x : CLC : ADC #$0010 : SEC : SBC !T+$00 : JSR p2_abs
    CMP #$0018 : BCS .nx
    LDA $0006,x : CLC : ADC #$0020 : SEC : SBC !T+$02 : JSR p2_abs
    CMP #$0020 : BCS .nx
    JSR p2_hitenemy
.nx:
    REP #$20
    TXA : CLC : ADC #$0049 : TAX
    CPX #$1A07 : BCC .e
    RTS

p2_special:            ; A16 X16: every live enemy takes $32 (what P1's special does, measured on v1.2.2)
    SEP #$20 : LDA #$32 : STA.l !HDM : REP #$20
    LDX #$1808
.e: SEP #$20
    LDA $0045,x : BEQ .nx
    LDA $001F,x : BEQ .nx : CMP #$FF : BEQ .nx
    LDA $0040,x : AND #$01 : BNE .nx
    REP #$20
    JSR p2_hitenemy2
.nx:
    REP #$20
    TXA : CLC : ADC #$0049 : TAX
    CPX #$1A07 : BCC .e
    RTS

p2_hitenemy:           ; X = enemy struct. Mirrors C1:43E1 (4 damage, always doubled since #13)
    SEP #$20 : LDA #$08 : STA.l !HDM : REP #$20
p2_hitenemy2:          ; damage in !HDM
    PHX
    PHD
    LDA #$0000 : TCD
    SEP #$20
    LDA $2A : PHA
    LDA.l !HDM : STA $2A   ; sword: 8 (4 doubled: since v1.1.3 (#13) C1:43C3 always takes the Normal path); special: $32
    LDA $001F,x : CMP $2A : BCS .dmg
    JSL $E70349            ; death sound, marks +$40
    LDA #$00 : STA $001F,x
    BRA .d
.dmg:
    JSL $E7030E            ; hit sound, HP -= $2A
    LDA $0048,x : CLC : ADC #$04 : CMP #$0A : BCC + : LDA #$0A
+   STA $0048,x            ; hit stun, as for the sword
.d: PLA : STA $2A
    REP #$30
    PLD
    PLX
    RTS

p2_hurt:               ; enemy bodies and projectiles hit P2 (life at 7E:1D43)
    REP #$30
    LDA.l !INV : BEQ + : DEC : STA.l !INV : RTS
+   LDA.l !P2X : CLC : ADC #$0010 : STA !T+$00
    LDA.l !P2Y : CLC : ADC #$0020 : STA !T+$02
    LDX #$1808
.e: SEP #$20
    LDA $0045,x : BEQ .nx
    LDA $001F,x : BEQ .nx : CMP #$FF : BEQ .nx
    LDA $0040,x : AND #$01 : BNE .nx
    LDA $0023,x : BEQ .nx
    REP #$20
    LDA $0004,x : CLC : ADC #$0010 : SEC : SBC !T+$00 : JSR p2_abs
    CMP #$0014 : BCS .nx
    LDA $0006,x : CLC : ADC #$0020 : SEC : SBC !T+$02 : JSR p2_abs
    CMP #$0018 : BCS .nx
    LDA $0023,x : AND #$00FF : BRL p2_ouch
.nx:
    REP #$20
    TXA : CLC : ADC #$0049 : TAX
    CPX #$1A07 : BCC .e
    LDX #$1A0A             ; projectile slots ($24 bytes, +0 live, +5/+7 world xy, +$0F damage)
.p: SEP #$20
    LDA $0000,x : BEQ .np
    LDA $000F,x : BEQ .np
    REP #$20
    LDA $0005,x : SEC : SBC !T+$00 : JSR p2_abs
    CMP #$0010 : BCS .np
    LDA $0007,x : SEC : SBC !T+$02 : SEC : SBC #$0008 : JSR p2_abs
    CMP #$0010 : BCS .np
    LDA $000F,x : AND #$00FF : BRL p2_ouch
.np:
    REP #$20
    TXA : CLC : ADC #$0024 : TAX
    CPX #$1CDA : BCC .p
    RTS

p2_ouch:               ; A = damage
    REP #$30
    STA !T+$00
    LDA #$003C : STA.l !INV
    SEP #$20
    LDA.l !CO_P2 : SEC : SBC !T+$00 : BEQ .dead : BCC .dead
    STA.l !CO_P2
    REP #$20
    RTS
.dead:                 ; down: P2 lies where it fell until P1 touches it or !DOWNT ticks pass
    LDA #$00 : STA.l !CO_P2
    REP #$20
    LDA #!DOWNT : STA.l !DOWN
    LDA #$0000 : STA.l !ATK : STA.l !INV
    RTS

; ---- drawing ------------------------------------------------------------------------------
p2_draw:
    REP #$30
    LDA.l !P2DRT : BEQ .nodma
    SEP #$20
    LDA $1581+10 : ORA $1581+20 : ORA $1581+30 : BNE .nodma   ; slots busy: next tick
    REP #$20
    LDA #$0080 : STA $1581+10+8 : STA $1581+20+8 : STA $1581+30+8
    LDA #$7880 : STA $1581+10+1 : LDA #$78C0 : STA $1581+10+3
    LDA #$76C0 : STA $1581+20+1 : LDA #$7980 : STA $1581+20+3
    LDA #$79C0 : STA $1581+30+1 : LDA #$77C0 : STA $1581+30+3
    LDA.l !P2SRC : STA $1581+10+6
    CLC : ADC #$0100 : STA $1581+20+6
    CLC : ADC #$0100 : STA $1581+30+6
    SEP #$20
    LDA.l !P2SRC+2 : STA $1581+10+5 : STA $1581+20+5 : STA $1581+30+5
    LDA #$01 : STA $1581+10 : STA $1581+20 : STA $1581+30
    REP #$20
    LDA #$0000 : STA.l !P2DRT
.nodma:
    REP #$30
    LDA.l !P2DRT : BEQ + : RTS        ; frame not uploaded yet: don't show stale tiles
+   LDA.l !INV : AND #$0004 : BEQ + : RTS   ; hit blink
+   LDA.l !DOWN : AND #$0002 : BEQ + : RTS  ; downed blink
+
    LDA.l !P2X : SEC : SBC $0069 : CLC : ADC.l !P2DX : STA !S+$F0   ; screen x
    LDA.l !P2Y : SEC : SBC $0067 : CLC : ADC.l !P2DY : STA !S+$F2   ; screen y
    SEP #$20
    LDA.l !P2PAL : ASL : ORA #$21 : STA !S+$F4                      ; attr
    REP #$20
    LDY #$0000
-   TYX
    LDA !S+$F0 : CLC : ADC.l p2_ox,x : STA !S+$F6
    LDA !S+$F2 : CLC : ADC.l p2_oy,x : STA !S+$F8
    LDA.l p2_tile,x : STA !S+$FA
    SEP #$20 : LDA !S+$F4 : CPY #$000C : BCC + : LDA #$29 : + : STA !S+$FB : REP #$20
    LDA #$0002 : STA !S+$FC                                         ; large
    JSR p2_put
    INY : INY
    CPY #$0010 : BNE -
    RTS

; put one OAM entry: x=$F6 (16-bit), y=$F8, tile low=$FA, attr=$FB, size bit=$FC (0/2)
p2_put:
    PHY
    LDA $1C : CMP #$0200 : BCC + : BRL .full
+   LDA !S+$F8 : CMP #$00E0 : BCC + : BRL .skip
+       ; off screen vertically
    LDA !S+$F6 : CMP #$0100 : BCC + : CMP #$FFF0 : BCS + : BRL .skip
+   LDA.l !INS : CMP $1C : BCS .app
    TAX                                      ; insert: move the entry at INS to the end
    LDY $1C
    LDA $2000,x : STA $2000,y
    LDA $2002,x : STA $2002,y
    TXA : LSR #2 : JSR p2_higet : STA !T+$08
    LDA $1C : LSR #2 : JSR p2_hiset
    LDA.l !INS : TAX : CLC : ADC #$0004 : STA.l !INS
    BRA .put
.app:
    LDA $1C : TAX
.put:
    SEP #$20
    LDA !S+$F6 : STA $2000,x
    LDA !S+$F8 : STA $2001,x
    LDA !S+$FA : STA $2002,x
    LDA !S+$FB : STA $2003,x
    REP #$20
    LDA !S+$F7 : AND #$0001 : ORA !S+$FC : STA !T+$08   ; x9 | size
    TXA : LSR #2 : JSR p2_hiset
    LDA $1C : CLC : ADC #$0004 : STA $1C
.skip:
.full:
    PLY
    RTS

p2_higet:              ; A = entry -> A = its 2 high-table bits
    PHA : AND #$0003 : ASL : TAY
    PLA : LSR #2 : TAX
    LDA $2200,x : AND #$00FF
-   CPY #$0000 : BEQ +
    LSR : DEY : BRA -
+   AND #$0003
    RTS
p2_hiset:              ; A = entry, !T+$08 = 2 bits
    PHA : AND #$0003 : ASL : TAY : TYA : STA !T+$06
    LDA !T+$08 : AND #$0003
-   CPY #$0000 : BEQ +
    ASL : DEY : BRA -
+   STA !T+$0E
    LDA !T+$06 : TAY : LDA #$0003
-   CPY #$0000 : BEQ +
    ASL : DEY : BRA -
+   EOR #$FFFF : STA !T+$06
    PLA : LSR #2 : TAX
    SEP #$20 : LDA $2200,x : AND !T+$06 : ORA !T+$0E : STA $2200,x : REP #$20
    RTS

; HP readout under P1's life bar: [P][2] then P2's life (7E1D43) in the HUD digits
p2_hud:
    REP #$30
    SEP #$20
    LDA $2046 : CMP #$0C : BEQ + : BRL .x
+             ; P1's "P" icon (entry 17, tile $10C) shown?
    LDA $2045 : CMP #$10 : BEQ + : BRL .x
+
    REP #$20
    LDA #$0000 : STA !S+$FC
    LDA #$310C : STA !S+$FA : LDA #$0018 : STA !S+$F6 : LDA #$001A : STA !S+$F8
    JSR p2_put
    LDA #$3129 : STA !S+$FA : LDA #$0020 : STA !S+$F6 : JSR p2_put
    LDA.l !CO_P2 : AND #$00FF
    PHA : LDA #$0030 : STA !S+$F6 : PLA
    LDX #$0000
-   CMP #$0064 : BCC + : SBC #$0064 : INX : BRA -
+   STA !T+$0C
    TXA : BEQ +                              ; hundreds (only if nonzero)
    JSR .dig
    LDA #$0001 : STA !T+$0A : BRA ++
+   LDA #$0000 : STA !T+$0A
++  LDA !T+$0C : LDX #$0000
-   CMP #$000A : BCC + : SBC #$000A : INX : BRA -
+   STA !T+$0C
    TXA : ORA !T+$0A : BEQ +                  ; tens
    TXA : JSR .dig
+   LDA !T+$0C : JSR .dig
.x: REP #$30
    RTS
.dig:                  ; A = digit 0-9
    CMP #$0005 : BCC + : CLC : ADC #$000B : + : CLC : ADC #$0127
    AND #$00FF : ORA #$3100 : STA !S+$FA
    JSR p2_put
    LDA !S+$F6 : CLC : ADC #$0008 : STA !S+$F6
    RTS

; pad nibble (bits: 0=R 1=L 2=D 3=U) -> facing 1..8 (0 = none/invalid)
; Anim ids (CE list per hero, same as P1's $14DC): walk 1-8 by facing, idle 9-12 (U D R L) for every hero;
; B attack U D R L = base+0..3: Hornisse 48 (stab), Sara 52 (fire shot pose), Ryo 56 (sickle).
; Diagonals attack with the vertical one, as P1 does.
p2_atkanim: db 0,0,0,2,1,1,1,3,0, 0,0,0,0,0,0,0
p2_atkbase: db 48,52,56
p2_atklen:  db 4,6,4      ; ticks (anim length: Hornisse 1+1+2, Sara 6 shown of 7, Ryo 1+1+1+1)
p2_atkhit:  db 2,4,2      ; ATK value on the hit tick (2nd tick of the swing)
p2_atkcyc:  db 20,28,40   ; min frames between swing starts = P1's own fastest cycle per hero, measured on v1.2.2: Hornisse 20 (B held), Sara 28 (B spam), Ryo 40 (B held or spam; one 3-strike burst)
p2_step:    db 4,4,8      ; base step per tick (C0:5DF3: 4 Hornisse/Sara, 8 Ryo)
p2_dirtab: db 0,3,7,0, 5,4,6,5, 1,2,8,1, 0,3,7,0
p2_dxtab:  db 0,1,$FF,0, 0,1,$FF,0, 0,1,$FF,0, 0,1,$FF,0
p2_dytab:  db 0,0,0,0, 1,1,1,1, $FF,$FF,$FF,$FF, 0,0,0,0
; swing centre offset by facing, per hero (Hornisse stab 24, Sara shot 32 (her B is a short-range shot; P2 has
; no projectile, so a longer box), Ryo sickle 18)
p2_afx: dw 0, 0, 24, 24, 24, 0, -24, -24, -24, 0,0,0,0,0,0,0
        dw 0, 0, 32, 32, 32, 0, -32, -32, -32, 0,0,0,0,0,0,0
        dw 0, 0, 18, 18, 18, 0, -18, -18, -18, 0,0,0,0,0,0,0
p2_afy: dw 0, -24, -24, 0, 24, 24, 24, 0, -24, 0,0,0,0,0,0,0
        dw 0, -32, -32, 0, 32, 32, 32, 0, -32, 0,0,0,0,0,0,0
        dw 0, -18, -18, 0, 18, 18, 18, 0, -18, 0,0,0,0,0,0,0
p2_ox:  dw 0,16,0,16,0,16, 0,16
p2_oy:  dw 0,0,16,16,32,32, 32,32
p2_tile: dw $88,$8A,$8C,$8E,$6C,$6E, $66,$68

assert pc() <= $FEC000

; =============================================================================================
; P2 scrolls the camera (co-op only; called from p2_field at the frame end, so the flag-off path is untouched).
; At the frame end the camera $0067/$0069 is compared by the NMI against $0832/$0834 (saved by the hero tick
; C0:3187 at its start) and the changed row/column is streamed (C0:063D); the BG scroll $0077/$0079 follows
; on the next tick (C0:2FD8). So a P2 push made here streams exactly like a P1 push made during the tick.
; If P1 didn't move the camera this tick and P2 is past the vanilla deadzone on the map's scroll axis
; ($007B: 0 vertical $30/$78, else horizontal $30/$B0), scroll one step ($0827) toward P2, as long as P1 stays
; fully on screen. P1's screen xy ($0806/$0807 and the copies at $1241-$1244/$143E/$1440) are refreshed.
; =============================================================================================
p2_cam:                ; A16 X16, D=$1400, DB=$7E
    LDA $0067 : CMP $0832 : BEQ + : BRL .x        ; P1 scrolled this tick
+   LDA $0069 : CMP $0834 : BEQ + : BRL .x
+   LDA.l !DOWN : BEQ + : BRL .x                  ; a downed P2 doesn't drag the camera
+   LDA $0825 : AND #$00FF : STA.l !P2T0          ; step (as C0:3385)
    SEP #$20 : LDA $007B : REP #$20 : BEQ + : BRL .h
+   ; ---- vertical
    LDA.l !P2Y : CMP $0811 : BPL + : BRL .x
+   CMP $0813 : BMI + : BRL .x
+   SEC : SBC $0067 : BMI .up : CMP #$0030 : BCC .up
    CMP #$0078 : BCS + : BRL .x
+   LDA $0817 : SEC : SBC $0067 : SEC : SBC.l !P2T0 : BPL + : BRL .x   ; P1 stays in the vanilla deadzone
+   CMP #$0030 : BCS + : BRL .x                                         ; (else C0:3320 pushes back: tug of war)
+   LDA $0067 : CLC : ADC.l !P2T0 : STA $0067
    LDX #$0003 : BRA .vset
.up:
    LDA $0817 : SEC : SBC $0067 : CLC : ADC.l !P2T0 : CMP #$0078 : BCC + : BRL .x   ; P1 stays in the deadzone
+   LDA $0067 : SEC : SBC.l !P2T0 : BPL + : BRL .x
+   STA $0067
    LDX #$0001
.vset:
    LDA $0817 : SEC : SBC $0067
    SEP #$20 : STA $0807
    BRL .cp
.h: ; ---- horizontal
    LDA.l !P2X : CMP $0811 : BPL + : BRL .x
+   CMP $0813 : BMI + : BRL .x
+   SEC : SBC $0069 : BMI .lf : CMP #$0030 : BCC .lf
    CMP #$00B0 : BCS + : BRL .x
+   LDA $0815 : SEC : SBC $0069 : SEC : SBC.l !P2T0 : BPL + : BRL .x
+   CMP #$0030 : BCS + : BRL .x
+   LDA $0069 : CLC : ADC.l !P2T0 : STA $0069
    LDX #$0002 : BRA .hset
.lf:
    LDA $0815 : SEC : SBC $0069 : CLC : ADC.l !P2T0 : CMP #$00B0 : BCC + : BRL .x
+   LDA $0069 : SEC : SBC.l !P2T0 : BPL + : BRL .x
+   STA $0069
    LDX #$0004
.hset:
    LDA $0815 : SEC : SBC $0069
    SEP #$20 : STA $0806
.cp:                   ; as the hero tick epilogue C0:31C3
    SEP #$20
    TXA : STA $0805 : STA $0065 : STA $0830   ; scroll direction (C0:3385/33DB)
    LDA.l p2_camfac,x : STA $0836  ; NMI smooth scroll (C0:05F7) dispatches on this facing
    REP #$20               ; NMI moves $0832/$0834 one smooth-scroll step toward the camera, then the next tick
    LDA $0825 : AND #$00FF ; resyncs them (C0:319C): pre-place them one step away so that one NMI lands exactly
    CMP #$0008 : BNE + : LDA #$0004 : BRA ++
+   CMP #$0004 : BNE + : LDA #$0002 : BRA ++
+   LDA #$0001
++  STA.l !P2T1
    CPX #$0001 : BNE + : LDA $0067 : CLC : ADC.l !P2T1 : STA $0832 : BRA .sp
+   CPX #$0003 : BNE + : LDA $0067 : SEC : SBC.l !P2T1 : STA $0832 : BRA .sp
+   CPX #$0002 : BNE + : LDA $0069 : SEC : SBC.l !P2T1 : STA $0834 : BRA .sp
+   LDA $0069 : CLC : ADC.l !P2T1 : STA $0834
.sp:
    SEP #$20
    PHD : PEA $0000 : PLD
    PHB : LDA #$00 : PHA : PLB
    %c0($C02FD8)                   ; BG scroll $0077/$0079 + stream the new edge (C0:3008/302F/305A/3080) + C0:3162
    PLB : PLD
    SEP #$20
    LDA $0806 : STA $1242 : STA $1244
    LDA $0807 : STA $1241 : STA $1243
    REP #$20
    AND #$00FF : STA $1440
    LDA $0806 : AND #$00FF : STA $143E
.x: REP #$30
    RTS
; Co-op enemy HP x1.5 (cap $FE; $00/$FF untouched): each new occupant of an enemy slot is scaled once, at the
; frame end after its spawn (C1:0487 loads HP from the spawn record). Flag-on path only. Bosses ($0900/$0B00) not yet.
p2_hpscale:            ; A16 X16, DB=$7E. Per enemy slot, once: HP < 170 -> x1.5 (mark 1); HP 170..254 (x1.5 would pass the
                       ; 1-byte cap, e.g. bosses at 254) -> refund mode (mark 2): every tick a third of the HP lost since
                       ; the last tick is given back (damage x2/3 == HP x1.5; the blow that reaches 0 still kills).
    LDY #$0000
.e: REP #$20
    TYA : ASL : TAX : LDA.l p2_slot,x : STA.l !T
    TAX : SEP #$20
    LDA $0045,x : BNE .act
    TYX : LDA #$00 : STA.l !HPMK,x : BRL .nx       ; empty slot: forget
.act:
    LDA $001F,x : STA.l !T+2
    TYX
    LDA.l !HPMK,x : BEQ .new
    CMP #$02 : BEQ .ref
    BRL .nx
.new:
    LDA.l !T+2 : BEQ .nx : CMP #$FF : BEQ .nx      ; HP not set yet / invulnerable
    CMP #$AA : BCS .big
    LDA #$01 : STA.l !HPMK,x
    LDA.l !T+2 : LSR : CLC : ADC.l !T+2
    BRA .put
.big:
    LDA #$02 : STA.l !HPMK,x
    LDA #$00 : STA.l !HACC,x
    LDA.l !T+2 : STA.l !HLAST,x
    BRA .nx
.ref:
    LDA.l !T+2 : BEQ .nx
    CMP.l !HLAST,x : BCS .sl                       ; no loss (or healed): just track
    EOR #$FF : SEC : ADC.l !HLAST,x                ; A = last - hp
    CLC : ADC.l !HACC,x : BCC .lp : LDA #$FF
.lp:
    CMP #$03 : BCC .acc
    SBC #$03 : PHA
    LDA.l !T+2 : INC : STA.l !T+2
    PLA : BRA .lp
.acc:
    STA.l !HACC,x
    LDA.l !T+2
.put:
    PHA
    REP #$20 : LDA.l !T : TAX : SEP #$20
    PLA : STA $001F,x
    TYX
.sl:
    STA.l !HLAST,x
.nx:
    REP #$20
    INY : CPY #$0007 : BCS .end : BRL .e
.end:
    RTS
; ---- $0900-block bosses (final boss fb: parts' HP 16-bit at $0900+(n-1)*$10, hit through the two hitbox objects
; in the sprite list at $7E5500/$7E5528 whose handler is D4:F422). A hit is pending in a hitbox object as
; +$20 = $04, +$25 = damage; D4:F422 applies it to the part it covers ($0963/$0964) next frame, with the game's own
; hit effect / kill. Co-op, frame end only: (1) P2's swing posts such a hit (3, once per swing) when P2 is at the
; hitbox; (2) every pending hit (P1's or P2's) is cut to 2/3 (mod-3 carry per hitbox) = boss HP x1.5.
; The final boss's second phase (C8, HP $0B00) uses the same hitbox objects and pending-hit bytes: see .c8.
p2_boss:               ; A16 X16, DB=$7E
    LDA.l !ATK : BNE +
    STA.l !BHIT            ; swing over: P2 may hit again
+   LDX #$0500 : LDY #$0000 : JSR .one
    LDX #$0528 : LDY #$0001 : JSR .one
    REP #$20
    RTS
.no:
    RTS
.one:
    SEP #$20
    LDA $5015,x : CMP #$C8 : BEQ .c8
    CMP #$D4 : BNE .no
    LDA $5013,x : CMP #$22 : BNE .no
    LDA $5014,x : CMP #$F4 : BNE .no
    BRL .c8a                           ; phase 1: same aimed test as phase 2 (there +$18..+$1F equal the sprite bounds)
.c8:                                   ; final boss phase 2 (C8 loop C0:77E8, one 16-bit HP at $0B00, damage C8:691B):
    LDA $5014,x : CMP #$A8 : BNE .no   ; same two hitbox objects, their +$13 pointer is C8:A80C/A838 (0) / C8:A834/A860 (1)
    LDA $0B06 : CMP #$01 : BEQ .c8a  ; C8:691B only takes hits while $0B06 == 1: P2 posts none outside that
.pj0:
    BRL .pend
.c8a:
    LDA.l !BHIT : BNE .pj0
    LDA.l !ATK : BEQ .pj0
    LDA $5020,x : BNE .pj0
    REP #$20                           ; P2's swing centre (as p2_swing: by facing and hero reach) must be inside the
    PHX                                ; object's collision rect +$18/+$1A (x,y) +$1C/+$1E (w,h), the one P1's sword
    LDA.l !P2HO : ASL #5 : STA.l !T+6  ; boxes are tested against, grown by !BM px on each side
    LDA.l !P2FAC : AND #$000F : ASL : CLC : ADC.l !T+6 : TAX
    LDA.l !P2X : CLC : ADC.w #$0010+!BM : CLC : ADC.l p2_afx,x : STA.l !T
    LDA.l !P2Y : CLC : ADC.w #$001C+!BM : CLC : ADC.l p2_afy,x : STA.l !T+2
    PLX
    LDA $501C,x : CLC : ADC.w #!BM*2 : STA.l !T+6
    LDA.l !T : SEC : SBC $5018,x : CMP.l !T+6 : BCS .pj
    LDA $501E,x : CLC : ADC.w #!BM*2 : STA.l !T+6
    LDA.l !T+2 : SEC : SBC $501A,x : CMP.l !T+6 : BCS .pj
    BRL .post
.pj:
    BRL .pend
.post:
    SEP #$20
    LDA #$04 : STA $5020,x
    LDA #$03 : STA $5025,x
    LDA #$01 : STA.l !BHIT
.pend:
    SEP #$20
    LDA $5020,x : CMP #$04 : BNE .clr
    PHX : TYX : LDA.l !BADJ,x : PLX
    CMP #$00 : BNE .out                ; this pending hit is already cut
    LDA $5025,x : STA.l !T+4
    PHX : TYX : LDA.l !BACC,x : PLX
    CLC : ADC.l !T+4 : BCC + : LDA #$FF
+   STA.l !T+6
    LDA #$00 : STA.l !T+8
-   LDA.l !T+6 : CMP #$03 : BCC +
    SBC #$03 : STA.l !T+6
    LDA.l !T+8 : INC : STA.l !T+8
    BRA -
+   PHX : TYX
    LDA.l !T+6 : STA.l !BACC,x
    LDA #$01 : STA.l !BADJ,x
    PLX
    LDA.l !T+4 : SEC : SBC.l !T+8 : BNE + : INC
+   STA $5025,x
    BRA .out
.clr:
    PHX : TYX : LDA #$00 : STA.l !BADJ,x : PLX
.out:
    RTS

; ---- final boss phase 2 hurts P2. The game tests P1 by hand in four routines (C8:619B body, C8:62D4 five shots at
; $0B7C+8n, C8:6469 / C8:657F arms), one per boss state $0B06 = 1..4, against the hero position $143E/$1440, and
; adds the damage into $0A27 (applied to P1 by C0:7877). Same boxes, same damage, same state gates here for P2's
; position; the result goes through p2_ouch (life, 60 ticks of !INV, downed). A shot that hits P2 is used up, as
; for P1. $0A27/$0A29 (P1's damage and hurt timer) are not touched.
macro bhr(neg, pos, fail)      ; A = signed distance: inside if -neg < A < pos
    BPL ?p
    EOR #$FFFF : INC : CMP.w #<neg> : BCS <fail>
    BRA ?k
?p: CMP.w #<pos> : BCS <fail>
?k:
endmacro
p2_bhurt:              ; A16 X16, DB=$7E
    LDA.l !DOWN : BNE .x
    LDA.l !INV : BNE .x
    LDA $5514 : CMP #$C8A8 : BEQ +
    CMP #$D4F4 : BNE .x
+   LDA.l !P2X : CLC : ADC $143E : SEC : SBC $0815 : STA.l !T      ; P2 in the boss code's hero coordinates
    LDA.l !P2Y : CLC : ADC $1440 : SEC : SBC $0817 : STA.l !T+2
    LDA #$0000 : STA.l !T+4
    LDA $5514 : CMP #$D4F4 : BNE + : BRL .ph1
.x: RTS
+   LDA $0B06 : AND #$00FF
    CMP #$0001 : BEQ .s1
    CMP #$0002 : BNE + : BRL .s2
+
    CMP #$0003 : BNE + : BRL .s3
+   CMP #$0004 : BNE .x : BRL .s4
.s1:                                   ; C8:619B
    LDA $0B02 : CLC : ADC #$0020 : SEC : SBC $0B10 : SEC : SBC.l !T : %bhr($0020,$0020,.s1b)
    LDA $0B04 : CLC : ADC #$0010 : SEC : SBC $0B12 : SEC : SBC.l !T+2 : %bhr($0038,$0018,.s1b)
    LDA #$0005 : STA.l !T+4
.s1b:
    LDA $0B02 : CLC : ADC #$0028 : SEC : SBC $0B10 : SEC : SBC.l !T : %bhr($0010,$0020,.s1c)
    LDA $0B04 : CLC : ADC #$0050 : SEC : SBC $0B12 : SEC : SBC.l !T+2 : %bhr($0018,$0018,.s1c)
    LDA #$000A : STA.l !T+4
.s1c:
    BRL .end
.s2:                                   ; C8:62D4 (state 2 handler C8:6259 skips it while $0B6C == 1)
    LDA $0B6C : AND #$00FF : CMP #$0001 : BNE + : BRL .end
+
    LDX #$0000
.sh:
    LDA $0B7C,x : AND #$00FF : BEQ .nsh
    LDA $0B7D,x : SEC : SBC $0B10 : SEC : SBC.l !T : %bhr($0008,$0018,.nsh)
    LDA $0B7F,x : SEC : SBC $0B12 : SEC : SBC.l !T+2 : BMI .nsh
    CMP #$0018 : BCS .nsh
    LDA.l !T+4 : CLC : ADC #$0004 : STA.l !T+4
    SEP #$20 : STZ $0B7C,x : REP #$20
.nsh:
    TXA : CLC : ADC #$0008 : TAX : CPX #$0028 : BCC .sh
    BRL .end
.s3:                                   ; C8:6469 (handler C8:640A: only while $0B5C != 0)
    LDA $0B5C : AND #$00FF : BEQ .e3
    LDA $0B5D : CLC : ADC #$0050 : SEC : SBC $0B10 : SEC : SBC.l !T : %bhr($0020,$0020,.e3)
    LDA $0B5F : CLC : ADC #$0040 : SEC : SBC $0B12 : SEC : SBC.l !T+2 : %bhr($0020,$0028,.e3)
    LDA #$0008 : STA.l !T+4
.e3:
    BRL .end
.s4:                                   ; C8:657F (handler C8:6520: only while $0B64 != 0)
    LDA $0B64 : AND #$00FF : BEQ .end
    LDA $0B65 : CLC : ADC #$0010 : SEC : SBC $0B10 : SEC : SBC.l !T : %bhr($0020,$0020,.end)
    LDA $0B67 : CLC : ADC #$0040 : SEC : SBC $0B12 : SEC : SBC.l !T+2 : %bhr($0020,$0028,.end)
    LDA #$0008 : STA.l !T+4
.end:
    LDA.l !T+4 : BEQ +
    JSR p2_ouch
    REP #$30
+   RTS
; phase 1 (D4 loop). The game's hero tests: D4:E7ED seven shots at $0988+8n (4), D4:EA81 the chaser at $09C0 (10),
; D4:ECD6 five objects at $09C9+16n (2), D4:EE8C the area attack while $0987 is 1..$36 (10: hero x >= $50, y < $50).
; A shot/object that hits P2 is cleared the way the game clears it for P1.
.ph1:
    LDX #$0000
.a: LDA $0988,x : AND #$00FF : BEQ .na
    LDA $098A,x : SEC : SBC.l !T : %bhr($0008,$0018,.na)
    LDA $098C,x : SEC : SBC.l !T+2 : BMI .na
    CMP #$0018 : BCS .na
    STZ $0988,x
    LDA.l !T+4 : CLC : ADC #$0004 : STA.l !T+4
.na:
    TXA : CLC : ADC #$0008 : TAX : CPX #$0038 : BCC .a
    LDA $09C0 : AND #$00FF : BEQ .nb
    LDA $09C3 : SEC : SBC.l !T : %bhr($0018,$0018,.nb)
    LDA $09C5 : SEC : SBC.l !T+2 : BMI .nb
    CMP #$0020 : BCS .nb
    LDA #$0001 : STA $09C0
    LDA.l !T+4 : CLC : ADC #$000A : STA.l !T+4
.nb:
    LDX #$0000
.c: LDA $09C9,x : AND #$00FF : BEQ .nc
    LDA $09CB,x : SEC : SBC.l !T : %bhr($0008,$0018,.nc)
    LDA $09CD,x : SEC : SBC.l !T+2 : BMI .nc
    CMP #$0018 : BCC .nc
    CMP #$0028 : BCS .nc
    STZ $09C9,x
    LDA.l !T+4 : CLC : ADC #$0002 : STA.l !T+4
.nc:
    TXA : CLC : ADC #$0010 : TAX : CPX #$0050 : BCC .c
    LDA $0987 : AND #$00FF : BEQ .nd
    CMP #$0037 : BCS .nd
    LDA.l !T : BMI .nd
    CMP #$0050 : BCC .nd
    LDA.l !T+2 : BMI +
    CMP #$0050 : BCS .nd
+   LDA.l !T+4 : CLC : ADC #$000A : STA.l !T+4
.nd:
    BRL .end

p2_slot: dw $1808,$1851,$189A,$18E3,$192C,$1975,$19BE
p2_camfac: db 0,1,3,5,7     ; scroll dir 1 up,2 right,3 down,4 left -> facing

; =============================================================================================
; Co-op: P1's fatal hit is taken by P2 while P2 is up, so the story rescue (C1:64F3) only runs when both
; are down. C1:015A is the death branch of the damage routine C1:0128 (after the C0:804B check), where
; rumble.asm put JSL h_death : NOP. Same 5 bytes, now JSL coop_death : NOP; flag off -> JML h_death (same stack,
; same RTL), +80 mc on the death path only.
; Flag on, P2 spawned, not downed, life >= 2: P1 survives with half of P2's life (the hit is applied as a
; normal hurt: return into C1:01AC = STA $10B6 / STZ $10BD / hurt effect / i-frames), and P2 goes down where
; it stands (revive by touch or timer as usual).
; =============================================================================================
assert pc() <= $FEC000   ; end of the FE9000 block (p2_*), coop_death below
org $C1015A
    JSL coop_death
    NOP

org $FEC000
coop_death:            ; A8 X? from C1:0154 SEP #$20; stack 1-3,s = C1:015D
    LDA.l !CO_FLAG+1 : CMP #$02 : BEQ .cand
.van:
    JML h_death
.cand:
    REP #$20
    LDA.l !CO_FLAG : CMP #$02C0 : BNE .v16
    LDA.l !CO_SIG : CMP #$5AA5 : BNE .v16
    LDA.l !P2SIG : CMP #$A55A : BNE .v16
    LDA.l !DOWN : BNE .v16
    SEP #$20
    LDA.l !CO_P2 : CMP #$02 : BCC .van
    LSR : PHA                      ; P1's new life = half of P2's
    LDA #$00 : STA.l !CO_P2
    REP #$20
    LDA #!DOWNT : STA.l !DOWN
    LDA #$0000 : STA.l !ATK : STA.l !INV
    LDA #$01AB : STA 2,s           ; RTL -> C1:01AC (hurt path); 1,s is the pushed life
    SEP #$20
    PLA
    RTL
.v16:
    SEP #$20
    BRA .van
assert pc() <= $FED000

; =============================================================================================
; coop-sep prototype: enemies target the NEAREST player (separate co-op track: these are mid-frame hooks, so the
; flag-off path is no longer cycle-identical to v1.2.2; it only has to behave the same).
; Per-enemy loop C1:01F1-0252 (slot $1801 = 0..6, X = $1803 = object; DB = $00, D = $0000): for a live enemy
;   C1:0229 JSR $0917 (targeting: C1:0D18 computes direction +$0F / range class +$10 from the player position)
;   C1:022C JSR $0FA4 (AI dispatch by type; handlers use the helpers C1:21E5/3982/39BD/39D7 and the step C1:3A92)
;   C1:022F JSR $0269 / C1:0232 JSR $3D18 / C1:0235 JSR $598B
; and then the P1-only parts: C1:023F JSR $3BBF, C1:0242 JSR $444E (contact damage into $10BD), C1:0245 JSR $5528.
; Enemy code reads the player position at 14 places only (all LDA/CMP/SBC abs): their operands now point at a
; "target" pair !TX/!TY instead of $0815/$0817 (same opcodes, same cycles). sep_ai (JML from C1:0229) sets the pair
; before each enemy's targeting+AI: P1's position, or P2's when co-op is on, P2 is spawned and up, and the enemy is
; nearer to P2 (|dx|+|dy| from the object's +4/+6). $0815/$0817 are never changed, so the hero code, the NMI, the
; P1 hit checks (C1:4576/45A5, FF:010F..) and C1:3BBF still see P1. v1 (14c2493) swapped P2 into $0815/$0817 instead:
; the tick spans frames, so NMI-side readers (e.g. the layer scroll C0:1EB0) could see P2's position; dropped.
; The two scripted loops that also call 0917+0FA4 (C1:46F4 death/rescue, C1:4A34) get the pair set to P1.
; =============================================================================================
!TX    = $1700        ; target x/y for the enemy AI. $16C4-$17FF: zero and never written in 62 states x 1500 f
!TY    = $1702        ; of random play on v1.2.2. Rewritten before every use, so nothing has to survive here.
!SVX   = $7FF1A8      ; scratch for the distance
!SVY   = $7FF1AA
!TGT   = $7FF1AC      ; 7 bytes: slot n's target this tick (0 = P1, 1 = P2), for QA

macro tx(addr)         ; operand of an "op $0815" at addr
org <addr>+1
    dw !TX
endmacro
macro ty(addr)
org <addr>+1
    dw !TY
endmacro
%tx($C10D3E) : %tx($C10DF6) : %tx($C10E53) : %tx($C10E71) : %tx($C13989) : %tx($C139DF) : %tx($C13A13)
%ty($C10D67) : %ty($C10DD1) : %ty($C10E9B) : %ty($C10ED2) : %ty($C121EC) : %ty($C139EF) : %ty($C13A00)

org $C10229
    JML sep_ai
    NOP #2             ; C1:022D-0237 are skipped (the chain below replaces them)
org $C146F4
    JML sep_s1
    NOP #2
org $C14A34
    JML sep_s2
    NOP #2

org $FEC100
sep_ai:                ; A8 X16 from the loop; A and X are reloaded by C1:0917, P must be kept
    PHP
    REP #$30
    LDA.l !CO_FLAG : CMP #$02C0 : BEQ .on
.p1:
    LDA.l $7E0815 : STA.l $7E0000+!TX
    LDA.l $7E0817 : STA.l $7E0000+!TY
    PLP
    PEA $0237          ; RTS chain: 0917 -> 0FA4 -> 0269 -> 3D18 -> 598B -> C1:0238
    PEA $598A
    PEA $3D17
    PEA $0268
    PEA $0FA3
    JML $C10917
.on:
    LDA.l !P2SIG : CMP #$A55A : BNE .p1
    LDA.l $7E1801 : AND #$0007 : TAY
    LDA.l !DOWN : BNE .t1
    LDA.l $7E0004,x : SEC : SBC.l $7E0815 : BPL + : EOR #$FFFF : INC
+   STA.l !SVX
    LDA.l $7E0006,x : SEC : SBC.l $7E0817 : BPL + : EOR #$FFFF : INC
+   CLC : ADC.l !SVX : STA.l !SVX                 ; distance to P1
    LDA.l $7E0004,x : SEC : SBC.l !P2X : BPL + : EOR #$FFFF : INC
+   STA.l !SVY
    LDA.l $7E0006,x : SEC : SBC.l !P2Y : BPL + : EOR #$FFFF : INC
+   CLC : ADC.l !SVY                              ; distance to P2
    CMP.l !SVX : BCC .p2
.t1:
    TYX : SEP #$20 : LDA #$00 : STA.l !TGT,x : REP #$20
    BRL .p1
.p2:
    TYX : SEP #$20 : LDA #$01 : STA.l !TGT,x : REP #$20
    LDA.l !P2X : STA.l $7E0000+!TX
    LDA.l !P2Y : STA.l $7E0000+!TY
    PLP
    PEA $0237
    PEA $598A
    PEA $3D17
    PEA $0268
    PEA $0FA3
    JML $C10917
sep_p1:                ; target = P1; P kept
    PHP
    REP #$20
    LDA.l $7E0815 : STA.l $7E0000+!TX
    LDA.l $7E0817 : STA.l $7E0000+!TY
    PLP
    RTS
sep_s1:
    JSR sep_p1
    PEA $46F9
    PEA $0FA3
    JML $C10917
sep_s2:
    JSR sep_p1
    PEA $4A39
    PEA $0FA3
    JML $C10917
assert pc() <= $FED000

; ---- coop-sep, bosses: the D4 (final boss, $0900 parts) and C8 ($0B00) boss code reads the player's SCREEN position
; $143E/$1440 at 12 + 10 places (SBC/CMP/LDA abs). Their operands now point at a boss target pair !BX/!BY.
; Both boss loops are in C0: the D4 readers are all inside D4:E770 and D4:EE8C (JSL at C0:7748 / C0:774F), the C8 readers
; inside C8:6087 (JSL at C0:7801). The JSLs at C0:7748 and C0:7801 go through sep_bossD / sep_bossC, which set the pair
; right before the boss code runs: $143E/$1440 (P1), or P2's screen position when co-op is on, P2 is up and P2 is nearer
; (|dx|+|dy|) to the centre of hitbox object 0 ($7E5500: +1/+3 screen xy, +7/+9 size, +$15 handler bank; none -> P1).
; No cost outside the two boss loops. $143E/$1440 are not modified.
!BX    = $1704
!BY    = $1706
!BTGT  = $7FF1B3      ; boss target this tick (0 = P1, 1 = P2), for QA
macro bx(addr)
org <addr>+1
    dw !BX
endmacro
macro by(addr)
org <addr>+1
    dw !BY
endmacro
%bx($D4E7F6) : %bx($D4E97D) : %bx($D4EA89) : %bx($D4EBA3) : %bx($D4ECDE) : %bx($D4EE9A)
%by($D4E80F) : %by($D4E989) : %by($D4EA9B) : %by($D4EBBC) : %by($D4ECF7) : %by($D4EEA2)
%bx($C861B7) : %bx($C86208) : %bx($C862EF) : %bx($C86485) : %bx($C8659B)
%by($C861D8) : %by($C86229) : %by($C8630C) : %by($C864A6) : %by($C865BC)
org $C07748
    JSL sep_bossD
org $C07801
    JSL sep_bossC

org $FEC200
sep_bossD:
    JSR sep_btgt
    JML $D4E770
sep_bossC:
    JSR sep_btgt
    JML $C86087
sep_btgt:              ; everything kept
    PHP
    REP #$30
    PHA
    LDA.l $7E143E : STA.l $7E0000+!BX
    LDA.l $7E1440 : STA.l $7E0000+!BY
    LDA.l !CO_FLAG : CMP #$02C0 : BEQ + : BRL .x
+   LDA.l !P2SIG : CMP #$A55A : BEQ + : BRL .x
+
    LDA.l !DOWN : BEQ + : BRL .p1
+   LDA.l $7E5515 : AND #$00FF : BNE + : BRL .p1
+
    LDA.l $7E5507 : LSR : CLC : ADC.l $7E5501 : STA.l !T+$00      ; hitbox centre
    LDA.l $7E5509 : LSR : CLC : ADC.l $7E5503 : STA.l !T+$02
    LDA.l !T+$00 : SEC : SBC.l $7E143E : BPL + : EOR #$FFFF : INC
+   STA.l !SVX
    LDA.l !T+$02 : SEC : SBC.l $7E1440 : BPL + : EOR #$FFFF : INC
+   CLC : ADC.l !SVX : STA.l !SVX                                  ; distance to P1
    LDA.l !P2X : SEC : SBC.l $7E0069 : STA.l !T+$04                ; P2 screen xy
    LDA.l !P2Y : SEC : SBC.l $7E0067 : STA.l !T+$06
    LDA.l !T+$00 : SEC : SBC.l !T+$04 : BPL + : EOR #$FFFF : INC
+   STA.l !SVY
    LDA.l !T+$02 : SEC : SBC.l !T+$06 : BPL + : EOR #$FFFF : INC
+   CLC : ADC.l !SVY
    CMP.l !SVX : BCS .p1
    LDA.l !T+$04 : STA.l $7E0000+!BX
    LDA.l !T+$06 : STA.l $7E0000+!BY
    SEP #$20 : LDA #$01 : STA.l !BTGT : REP #$20
    BRA .x
.p1:
    SEP #$20 : LDA #$00 : STA.l !BTGT : REP #$20
.x: PLA
    PLP
    RTS
assert pc() <= $FED000
