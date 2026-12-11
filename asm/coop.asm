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
!CO_DOWN = $7F80F8   ; word: P2 downed ticks left (0 = up). Lives here, not $7FFxxx: ending/shop
                     ; scene loads wipe $7FF000-$7FFFFF (tilemap scratch). $7F80F0-FF is also a
                     ; tilemap buffer wiped by some scene loaders; !CB_* restores it.
!CO_HERO = $7F80FA   ; P2's hero 1-3 once spawned (0 = not yet / auto)
!TRARM   = $7F80FB   ; 1 = ignore P1-touch revive until P1 leaves the radius (after a downed regroup)
!CB_FLAG = $7E1D40   ; backup copy, same 16-byte layout (F0-FF <-> 1D40-1D4F)
!CB_P2   = $7E1D43
!CB_SIG  = $7E1D46
!CB_DOWN = $7E1D48
!CB_HERO = $7E1D4A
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
    REP #$20 : LDA #$0000 : STA.l !CO_DOWN : SEP #$20   ; shop / Lisa rescue: P2 comes back up
    LDA.l !CO_P2+1 : STA.l !CO_P2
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
    LDX #$000E
-   LDA.l !CO_FLAG,x : STA.l !CB_FLAG,x : DEX : DEX : BPL -
    BRA .x
.p0:                   ; primary lost (or new): rebuild it from an intact backup
    LDA.l !CB_FLAG : CMP #$02C0 : BNE .x
    LDX #$000E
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
; P2 = its own hero palette in an OBJ palette of its own (p2_palmgr: free, else an idle loaded one handed back on use).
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
!P2PAL = $7FF122      ; OBJ palette in use (0..7; 4 = sharing P1's, only while no slot can be had)
!P2TRK = $7FF100      ; tracker byte the game expects at P2's slot ($1DEF+p: 0 = free, else the game's palette id+1 we borrow)
!PCOOL = $7FF101      ; ticks before P2 may borrow a loaded slot again (after handing one back)
!P2PID = $7FF102      ; P2's palette id now in its slot
!PREF  = $7FF104      ; tick counter for the periodic palette re-check
!PUSED = $7FF105      ; OBJ palettes used by the game's sprites this tick (bit p)
!PHI   = $7FF106      ; scratch: OAM high-table bits being walked
!PIDLE = $7FF108      ; 8 bytes: ticks each OBJ palette has gone unused by the game's sprites (cap 255)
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
!INV   = $7FF13A      ; P2 invulnerability ticks (gameplay; duration unchanged by blink)
!P2BLK = $7FF184      ; visual hit-blink window (16 ticks; hide on 5 and 1, like P1's two isolated frames)
!P2HSEL = $7FF13C     ; RAM override of P2's hero (1 Hornisse, 2 Sara, 3 Ryo; 0 = use the ROM param)
!P2HERO = $7FF13E     ; P2's hero in use (resolved at spawn, never equal to P1's $1430)
!P2FT   = $7FF170     ; P2's frame table (CE: offset, from CE:(h-1)*4)
!P2AL   = $7FF172     ; P2's anim list (CE:(h-1)*4+2)
!P2HO   = $7FF174     ; (h-1): index into the per-hero tables
!DOWN   = $7F80F8     ; same as !CO_DOWN; persistent (was $7FF176, wiped on scene loads)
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
!SPA    = $7FF1B0     ; P2 special: pose ticks left (P2 holds its hero's special anim, can't move/swing)
!SPTN   = $7FF1B2     ; 1 = the screen tint running now was started by P2's special (P2 stops it)
!LDID   = $7FF1B6     ; low byte of the last coop_ld return address (which loader ran), debug only
!P2NEW  = $7FF1B4     ; ticks since a (re)spawn (+$8000 once the first tile upload is queued), 0 once it has gone out: P2 isn't drawn before (its VRAM
                      ; tiles still hold whatever was there: a noise block on joins while the game's DMA slots were busy)
!SPLEN  = 24          ; pose length (ticks): 16 to the blast + 8
!SPTON  = 16          ; !SPA value at which the tint starts (8 ticks in, so its peak lands on the blast)
!BM     = 12          ; px margin around the phase-2 boss collision rect for P2's swing centre
!BACC   = $7FF1A4     ; 2 bytes: boss damage carry (mod 3) per hitbox
!XPRB   = $7FF1D0     ; $A55A while the event probe runs on P2's position (only exits dispatch then)
!XARM   = $7FF1D2     ; P2 exits armed (P2 moved >= 16 px from its spawn point)
!XSX    = $7FF1D4     ; P2 spawn x/y
!XSY    = $7FF1D6
!XP1X   = $7FF1D8     ; P1's real x/y while $0815/$0817 hold P2's probe position
!XP1Y   = $7FF1DA
!XFIR   = $7FF1DC     ; P2's probe started a script (P1's position is then the script's business)
!XSV  = $7FF1E0        ; 8 words: $0815 $0817 $0819 $081B $0821 $0823 $00A7 $0829   ($7FF1B4-$7FF1DF is left free:
!XSTP = $7FF1F0        ; step of the probe being run                               the merge puts targeting vars there)
!XST2 = $7FF1F2        ; pending second probe step (8 px stepper: 4 first, then 8), 0 = none
; P2 palette HDMA (state + tables in $7FFC00-$7FFEFF: never touched by the game in 167 states x 400 f, except credits/endings
; where co-op isn't drawn). Tables: 2 buffers $7FFC00 / $7FFD00, per buffer +$00 ch3 (mode 3 -> $2121,$2121,$2122,$2122:
; address + colour a), +$60 ch5 / +$B0 ch7 (mode 2 -> $2122 x2: colours a+1, a+2).
!HMODE  = $7FFEE0     ; 0 off, 1 own slot (P2's colours rewritten at the top of every frame), 2 shared band
!HSLOT  = $7FFEE1     ; OBJ palette the HDMA writes
!HBUF   = $7FFEE2     ; table buffer the next build goes to (0/1)
!PDRAW  = $7FFEE3     ; OBJ palette P2 is drawn with (= !P2PAL, or the band slot)
!HSY    = $7FFEE4     ; 16: P2's screen y (band top)
!HBLK   = $7FFEE6     ; palettes used by game sprites near P2's rows
!HB2    = $7FFEE7     ; scratch: high-table bits of the entry
!HTMP   = $7FFEE8     ; 16 scratch
!HTMP2  = $7FFEEA     ; 16 scratch
!HNMI   = $7FFEEC     ; NMI counter at the last table build (watchdog)
!HCNT   = $7FFEED     ; entry line count
!HPHI   = $7FFEEE     ; high-table bits being walked
!HY3    = $7FFEF0     ; 16: ch3 write pointer
!HY5    = $7FFEF2     ; 16: ch5 write pointer (ch7 = +$50)
!HADR   = $7FFEF4     ; CGRAM address of the group's first colour
!HLC    = $7FFEF5     ; count of a group's 5th entry
!HG     = $7FFEF6
!HRX    = $7FFEF8     ; 16: ROM offset (C8:D000+) of the restore palette's colour 1
!HPX    = $7FFEFA     ; 16: same for P2's palette
!HWRAP  = $7FFEFC     ; slot+1 whose own palette is still to be put back on lines 0-4 (a bottom 'wrap' band), 0 none
!HTRK   = $7FFED6     ; tracker byte at P2's own slot when P2 took it
!HPM    = $7FFED7     ; mode before this build
!HPS    = $7FFED8     ; slot before this build
!HTMPM  = $7FFED9     ; p2_hmine scratch
!HGAME  = $7FFEDA     ; count: the game took one of channels 3/5/7 while ours was on (debug/QA)
!HLO    = $7FFED0     ; 16: band rows (scan) lo
!HHI    = $7FFED2     ; 16: hi
!HB0    = $7FFED4     ; 16: second range rows 0..HB0 ($FFFF none)
!HPMK   = $7FF178     ; 7 bytes: enemy slot n already HP-scaled for co-op (cleared when the slot empties)

; Field frame end (C0:90CF, only called by the field loops) posts the frame command $32 to the
; NMI wait: LDA #$32 : JMP $8D77. We take over those 5 bytes, so the credits, ending and every other
; scene keep the untouched C0:8D77 wait. Timing contract (flag off == v1.1.1, bit for bit):
;  * p2_fw replays 8D77's prologue, then exits into C0:031E, a byte-identical copy of the vanilla spin
;    (LDA $0084 : BNE : PLP : RTS), so every cycle after the NMI is the same as vanilla;
;  * the flag-off path is padded to a whole number of spin periods, so the NMI lands on the same
;    loop phase. Padding found by sweep (m3/); verified with fin/soak/off. Don't edit this path.
!C0SPIN = $C0031E
org $C04531
    JSL coop_ld : NOP      ; was LDA #$00 : STA $4200 (5 bytes)
org $C046BF
    JSL coop_ld : NOP      ; was LDA #$00 : STA $4200 (5 bytes)
org $C0474D
    JSL coop_ld : NOP      ; was LDA #$00 : STA $4200 (5 bytes)
org $C0480C
    JSL coop_ld : NOP      ; was LDA #$00 : STA $4200 (5 bytes)
org $C05365
    JSL coop_ld : NOP      ; was LDA #$00 : STA $4200 (5 bytes)
org $C064EA
    JSL coop_ld : NOP      ; was LDA #$00 : STA $4200 (5 bytes)
org $C06585
    JSL coop_ld : NOP      ; was LDA #$00 : STA $4200 (5 bytes)
org $C079C7
    JSL coop_ld : NOP      ; was LDA #$00 : STA $4200 (5 bytes)
org $C07AAA
    JSL coop_ld : NOP      ; was LDA #$00 : STA $4200 (5 bytes)
org $C00E82
    JSL coop_sp            ; special-item pickup (script op at C0:0E80): was LDA $10B8 : CMP #$05 : BEQ +4 : INC A : STA $10B8 (11 bytes)
    NOP #7
org $C04643
    JSL coop_fo            ; was SEP #$20 : LDA #$00 (4 bytes), C0:4641 fade-out: PHP : PHY : SEP #$20 : LDA #$00 : LDX #$2FFF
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
    SEP #$20
    JSR p2_hwd                                    ; P2 palette HDMA off when the field loop stopped building it
    LDA.l $7E14F0 : BEQ +                         ; title attract demo ($14F0 = DP $1400 + $F0, the game's demo flag): no co-op in
    REP #$20 : LDA #$0000                          ; the demo, and none carries out of it (flag + backup cleared; saved P2 stats stay)
    STA.l !CO_FLAG : STA.l !CB_FLAG : STA.l !P2SIG
    BRL p2_no
+   REP #$20
    LDA 2,s            ; 90CF's caller (C0:800C jumps in from elsewhere; skip it)
    CMP #$80A5 : BEQ +
    CMP #$80D4 : BEQ +
    CMP #$8453 : BEQ +
    BRA p2_no
+   JSR coop_sync
    REP #$20
    LDA.l !CO_FLAG : CMP #$02C0 : BNE p2_no
    LDA.l !CO_SIG : CMP #$5AA5 : BNE p2_no
    BRL p2_field
p2_no:
    SEP #$20
    JML !C0SPIN
p2_join2:               ; pad 2 pressed Start on the field with co-op off: turn co-op on, P2 = P1's stats
    LDA.l $7E14F0 : BEQ + : BRL p2_no             ; not in the attract demo (was LDA $00F0: wrong address, never set)
+   LDA.l $00421B : AND #$20 : BEQ + : BRL p2_no      ; Select+Start is "leave": don't rejoin while it's held
+                         ; not in the attract demo
    REP #$20
    LDA 2,s
    CMP #$80A5 : BEQ +
    CMP #$80D4 : BEQ +
    CMP #$8453 : BEQ +
    BRL p2_no
+   SEP #$20
    REP #$20 : LDA.l !CO_SIG : CMP #$5AA5 : SEP #$20 : BEQ +  ; keep saved P2 stats
    REP #$20 : LDA.l !CB_SIG : CMP #$5AA5 : SEP #$20 : BNE ++ ; primary wiped after load: use backup
    LDA.l !CB_P2   : STA.l !CO_P2
    LDA.l !CB_P2+1 : STA.l !CO_P2+1
    LDA.l !CB_P2+2 : STA.l !CO_P2+2
    LDA.l !CB_HERO : STA.l !CO_HERO
    BRA +
++  LDA $10B7 : STA.l !CO_P2 : STA.l !CO_P2+1     ; first join: P2 starts from P1's stats
    LDA $10B8 : STA.l !CO_P2+2
+   LDA #$00 : STA.l !CO_TURN
    REP #$20
    LDA #$02C0 : STA.l !CO_FLAG
    LDA #$5AA5 : STA.l !CO_SIG
    LDA #$0000 : STA.l !P2SIG : STA.l !DOWN       ; spawn next to P1
    LDX #$000E
-   LDA.l !CO_FLAG,x : STA.l !CB_FLAG,x : DEX : DEX : BPL -
    BRL p2_cand
p2_field:
    SEP #$20
    LDA $0084 : BNE .hold
    ; NMI already presented this frame (tiny race). Still run P2 gameplay so a
    ; longer p2_draw (visible during DMA wait / short hit-blink) cannot drop a
    ; movement or combat tick. Skip OAM and $0084 — too late to hold this frame.
    REP #$30
    PHB
    PHD
    LDA #$1400
    TCD
    SEP #$20
    LDA #$7E
    PHA
    PLB
    JSR p2_tick
    JSR p2_combat
    JSR p2_cam
    JSR p2_hpscale
    JSR p2_boss
    JSR p2_bhurt
    REP #$30
    PLD
    PLB
    SEP #$20
    LDA #$32 : STA $0084   ; wait for the next NMI so the field loop does not
    JML !C0SPIN            ; tight-spin without auto-joypad (A must be 8-bit)
.hold:
    STZ $0084          ; hold the frame back until P2 is in the OAM buffer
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
    JSR p2_hdma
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
    REP #$20 : JSR p2_palguard : JSR p2_hoff : SEP #$20
    LDA.l !P2HID : INC : STA.l !P2HID
    CMP #$10 : BCC .done
    REP #$20
    JSR p2_tintoff
    LDA #$0000 : STA.l !SPA
    STA.l !P2SIG   ; respawn next to P1 when the hero reappears
    STA.l !HPMK : STA.l !HPMK+2 : STA.l !HPMK+4 : STA.l !HPMK+6   ; new room: rescan enemy slots
                     ; DOWN is kept: a downed P2 stays down across room changes / cutscenes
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
    LDA #$0001 : STA.l !P2NEW
    JSR p2_tintoff                ; no special pose/tint carried into a (re)spawn
    LDA #$0000 : STA.l !SPA
    LDA.l !P2X : STA.l !XSX : LDA.l !P2Y : STA.l !XSY
    LDA #$0000 : STA.l !XARM
    LDA.l !DOWN : BNE .dn
    SEP #$20
    LDA.l !CO_P2 : BNE ++
    LDA.l !CO_P2+1 : LSR : BNE +++ : INC
+++ STA.l !CO_P2
++  REP #$20
    BRA +
.dn:
    SEP #$20 : LDA #$01 : STA.l !TRARM : REP #$20   ; just regrouped while down: don't instant-revive
+   JSR p2_hero
    JSR p2_palrel                 ; palette: re-picked by p2_palmgr this same tick
    SEP #$20
    LDA #$04 : STA.l !P2PAL
    LDA #$00 : STA.l !PCOOL : STA.l !PREF
    LDX #$0007
-   STA.l !PIDLE,x : DEX : BPL -
    REP #$20
    RTS

p2_hero:               ; A16 X16: resolve P2's hero and its CE tables
    LDA.l !P2HSEL : AND #$00FF : BNE +
    LDA.l coop_p2hero : AND #$00FF
    BNE +
    LDA.l !CO_HERO : AND #$00FF          ; saved hero (SRAM / previous spawn)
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
    SEP #$20 : STA.l !CO_HERO : REP #$20
    DEC : STA.l !P2HO
    ASL #2 : TAX
    LDA.l $CE0000,x : STA.l !P2FT
    LDA.l $CE0002,x : STA.l !P2AL
    RTS

; P2's OBJ palette. The game has no palette allocator: room data names the enemy slots (C1:63EC via $1DFF+p),
; hero effects use 0/1/3 (C1:5AA7; Sara also 2), the loader C0:8EC5 records (id+1) in $1DEF+p. Every tick:
; - note which OBJ palettes the game's sprites use this tick (OAM buffer, before P2 is drawn);
; - P2 keeps its slot while the game neither loads another palette there ($1DEF+p changed) nor draws with it;
;   if a game sprite needs it, the game's palette is put back first (same NMI, before that OAM is shown);
; - otherwise pick: free slot 7,6,5,3,2,1,0 (tracker 0, unused) -> loaded slot unused for 16+ ticks
; (7,6,5 only, and not while a C8 boss runs ($0950): its sprites are added after this hook; the game's tracker byte is kept so it never reloads its own) -> P1's palette 4 for now;
; - reloaded (id recomputed: Hornisse's armour) 6 ticks after a spawn, then every 8 ticks: some CGRAM writes (room
;   fade-ins, Sara's special-attack flash) don't go through the tracker and leave the slot black or junk.
p2_palguard:           ; hero not drawn this tick (blink / cutscene): p2_tick doesn't run, but the game's
    LDA.l !P2SIG : CMP #$A55A : BNE +   ; sprites may still want the slot P2 holds: scan and hand it back
    JSR p2_palscan
    LDA.l !P2PAL : CMP #$04 : BEQ +
    REP #$20 : AND #$00FF : TAX : SEP #$20
    LDA $1DEF,x : CMP.l !P2TRK : BNE ++
    LDA.l !PUSED : AND.l p2_bit,x : BEQ +
    JSR p2_palgive
++  LDA #$04 : STA.l !P2PAL
+   REP #$30
    RTS

p2_palrel:             ; A16 X16: P2 leaves / respawns: hand a borrowed slot back (game's palette reloaded)
    SEP #$20
    LDA.l !P2PAL : CMP #$04 : BEQ + : CMP #$08 : BCS +   ; 4 = sharing; >7 = never set (power-on RAM)
    LDA.l !P2TRK : BEQ +
    LDA.l !P2PAL : REP #$20 : AND #$00FF : TAX : SEP #$20
    LDA $1DEF,x : CMP.l !P2TRK : BNE +              ; the game has reloaded it itself
    JSR p2_palgive
+   LDA #$04 : STA.l !P2PAL
    REP #$20
    RTS

p2_palscan:            ; A8 X16 -> !PUSED, !PIDLE updated
    SEP #$20
    LDA #$00 : STA.l !PUSED
    LDX #$0000             ; all 128 entries, visible ones only (unused entries sit at x=256 via the high table,
    TXY                    ; often with stale attrs, e.g. P2's own from the last tick)
-   TXA : AND #$0C : BNE +
    LDA $2200,y : STA.l !PHI : INY      ; next 4 entries' high bits
+   LDA.l !PHI : LSR : PHP : LSR : STA.l !PHI : PLP
    BCC +                               ; x bit 8 set: x 256..496 is off screen (unused entries sit at 496);
    LDA $2000,x : CMP #$F1 : BCC ++     ; 497+ wraps into column 0 for 16-px sprites
+   LDA $2001,x : CMP #$E0 : BCS ++
    LDA $2003,x : LSR : BCC +           ; P2's own tiles ($188-$18E, $16C/$16E; $166/$168 shadow) don't count:
    LDA $2002,x : CMP #$88 : BCC +++    ; stale copies of last tick's P2 linger past the game's entries
    CMP #$90 : BCC ++ : BRA +
+++ CMP #$66 : BEQ ++ : CMP #$68 : BEQ ++ : CMP #$6C : BEQ ++ : CMP #$6E : BEQ ++
+   LDA $2003,x : LSR : AND #$07
    PHX : REP #$20 : AND #$0007 : TAX : SEP #$20 : LDA.l p2_bit,x : PLX
    ORA.l !PUSED : STA.l !PUSED
++  INX #4 : CPX #$0200 : BCC -
    LDX #$0007
-   LDA.l !PUSED : AND.l p2_bit,x : BEQ +
    LDA #$00 : BRA ++
+   LDA.l !PIDLE,x : INC : BNE ++ : DEC
++  STA.l !PIDLE,x
    DEX : BPL -
    RTS

p2_palgive:            ; A8, X = P2's slot, which a game sprite needs: put the game's palette back (if it had one)
    JSR p2_hoff                                     ; first stop the HDMA writing P2's colours there: the load below
                                                    ; waits for an NMI, which also latches $420C from $0831
    LDA #$18 : STA.l !PCOOL
    LDA.l !P2TRK : BEQ +                            ; was free: nothing of the game's to put back
    REP #$20 : AND #$00FF : DEC : STA.l !P2PID
    JSR p2_palload                                  ; the game's own palette back (tracker = P2TRK again)
+   SEP #$20
    RTS

p2_palmgr:             ; A16 X16, DB=$7E, D=$1400
    JSR p2_palscan
    LDA.l !PCOOL : BEQ + : DEC : STA.l !PCOOL
+   LDA.l !P2PAL : CMP #$04 : BEQ .pick
    REP #$20 : AND #$00FF : TAX : SEP #$20
    LDA $1DEF,x : CMP.l !P2TRK : BNE .pick         ; the game loaded its own palette there: it's the game's now
    LDA.l !PUSED : AND.l p2_bit,x : BNE .give      ; a game sprite uses this palette this tick
    LDA.l !P2TRK : BEQ + : LDA $0950 : BEQ +       ; borrowed enemy slot while a C8 boss is up (it draws after
    CPX #$0005 : BCS .give                          ; this hook, so its use can't be seen): hand back
+
    LDA.l !PREF : INC : BNE + : LDA #$80
+   STA.l !PREF                                     ; 1..255 after (re)spawn, then 128..255 round and round
    LDA.l !HMODE : CMP #$01 : BEQ .keep              ; P2's own slot is rewritten by HDMA every frame: no reload
    LDA.l !PREF
    CMP #$06 : BEQ .rel : AND #$07 : BNE .keep       ; 6 ticks after a spawn, then every 8 ticks (~32 frames)
.rel:                  ; reload: room fade-ins and other CGRAM writes the tracker doesn't record (a room's
    REP #$20 : JSR p2_palid                         ; fade-in left a free slot at all zeros) would leave P2 wrong
    STA.l !P2PID : JSR p2_palload                  ; X = slot
.keep:
    REP #$20
    RTS
.give:
    JSR p2_palgive
.pick:
    LDA #$04 : STA.l !P2PAL
    LDY #$0000
-   TYX : LDA.l p2_ordf,x : BMI .borrow
    REP #$20 : AND #$00FF : TAX : SEP #$20
    LDA $1DEF,x : BNE +
    LDA.l !PUSED : AND.l p2_bit,x : BEQ .take
+   INY : BRA -
.borrow:
    LDA.l !PCOOL : BNE .none
    LDY #$0000
-   TYX : LDA.l p2_ordb,x : BMI .none
    REP #$20 : AND #$00FF : TAX : SEP #$20
    CPX #$0005 : BCC ++ : LDA $0950 : BNE +         ; C8 bosses (C0:797E) draw after this hook: their enemy slots
++  LDA $1DEF,x : BEQ +                             ; are off limits (hero-effect slots 1/2 are still seen)
    LDA.l !PIDLE,x : CMP #$08 : BCS .take
+   INY : BRA -
.none:
    REP #$20
    RTS
.take:                 ; A8, X = slot
    LDA $1DEF,x : STA.l !P2TRK
    TXA : STA.l !P2PAL
    REP #$20 : JSR p2_palid : STA.l !P2PID
    SEP #$20 : JSR p2_husable : BCS +               ; HDMA puts P2's colours in from the next frame: no NMI load
    JSR p2_palload
+   REP #$20
    RTS
p2_husable:            ; A8 -> C set: the palette HDMA can run (ours already, or channels 3/5/7 idle)
    LDA.l !HMODE : BEQ +++ : BPL +     ; $81 (watchdog off): check the game's bits like off
+++ LDA.l $000831 : AND.l p2_hmask : BNE ++
+   SEC
    RTS
++  CLC
    RTS

p2_palid:              ; A16 X16 -> A16 = P2's hero palette id (as C0:9048 picks it for P1). Keeps X.
    PHX
    LDA.l !P2HERO : AND #$00FF : CMP #$0001 : BNE .tab
    PHB : PEA $0000 : PLB : PLB
    %c0($C0907B)                  ; Hornisse: armour-dependent ($90/$92/.../$BF)
    PLB
    PLX
    RTS
.tab:
    ASL : TAX : LDA.l $C090C7,x   ; Sara $8D, Ryo $93
    PLX
    RTS

p2_palload:            ; X16 = OBJ palette 0..7, !P2PID = palette id; loads it, then writes !P2TRK back into
    SEP #$20           ; the tracker (the loader sets id+1 there). Keeps X. Returns A8.
    PHX
    TXA : ASL #4 : ORA #$80 : STA $28   ; CGADD = 128 + 16p
    LDA $2A : PHA                       ; C0:8EC5 reads $29 as a WORD (id*32+$D000): $2A must be 0 or the DMA reads
    STZ $2A                             ; some other palette (the flash effect leaves junk there: P2's slot went wrong)
    LDA.l !P2PID : STA $29
    LDX #$0020 : STX $2B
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
    PLA : STA $2A
    PLX
    SEP #$20
    LDA.l !P2TRK : STA $1DEF,x
    RTS

p2_bit:  db $01,$02,$04,$08,$10,$20,$40,$80
p2_ordf: db 7,6,5,3,2,1,0,$FF
p2_ordb: db 7,6,5,2,1,$FF      ; enemy slots first (OBJ colour math only applies to 4-7), then the idle hero-effect slots

; ---- P2 palette by HDMA --------------------------------------------------------------------------
; The game's own HDMA uses channels 0/2 on the field ($0831 -> $420C each NMI, C0:043D); 3, 5 and 7 are never used for
; DMA or HDMA there (credits only). Two uses, rebuilt every tick into the idle table buffer (the PPU reloads
; $43x2/3 at the next frame start, the same frame the tick's OAM goes up):
; - own slot (!P2PAL 0-7, not 4): P2's 15 colours are written on lines 0-4 of every frame, so CGRAM writes the tracker
;   doesn't see (fade-ins, Sara's flash, hero-effect colour cycling) are undone within a frame: no periodic reload
;   through the NMI ($35 job + a skipped frame command, which delayed P2's tile DMA);
; - no slot free (!P2PAL = 4): a band. Pick an OBJ palette (3,0,7,6,5,4; never the cycled hero-effect 1/2; 5-7 not
;   during C8 bosses, which draw after this hook) that no game sprite uses on P2's rows +-8; P2's colours go in on the
;   5 lines above P2 and the slot's own palette (ROM C8:D000 + (tracker-1)*32) back on the 5 lines below it.
p2_hmask: db $A8                      ; channels 3,5,7 ($00 = HDMA never enabled: the test twin)
p2_ordh:  db 3,0,7,6,5,4,$FF

p2_hoff:               ; field loop context (D=$1400, DB=$7E), any size: HDMA off now (bits out of $0831, latched by the
    PHP : SEP #$20     ; next NMI). A wrap table left P2's colours in its slot at frame end: the slot's own palette goes
    LDA.l !HMODE : BEQ + ; back through the NMI loader (as p2_palgive)
    PHA
    LDA #$00 : STA.l !HMODE
    JSR p2_hmine : AND.l p2_hmask : EOR #$FF : AND.l $000831 : STA.l $000831   ; ours only
    PLA : AND #$7F : CMP #$01 : BNE ++
    JSR p2_hleave                     ; own slot: the game's palette back if it loaded one there meanwhile
++
    LDA.l !HWRAP : BEQ +
    JSR p2_hfix
+   PLP
    RTS

p2_hmine:              ; A8, any DB -> A = the $0831 bits of channels 3/5/7 whose registers are still ours. The game has
    LDA #$00 : STA.l !HTMPM           ; its own HDMA set-ups on these (NMI jobs $39 ch7 windows, $3E/$40 ch5, $3B ch3; the
    LDA.l $004331 : CMP #$21 : BNE +  ; ending/credits in EA/EB): a channel it has set up is never touched or switched off
    LDA.l $004330 : CMP #$03 : BNE +
    LDA.l $004334 : CMP #$7F : BNE +
    LDA.l $004333 : AND #$FE : CMP #$FC : BNE +
    LDA #$08 : STA.l !HTMPM
+   LDA.l $004351 : CMP #$22 : BNE +
    LDA.l $004350 : CMP #$02 : BNE +
    LDA.l $004354 : CMP #$7F : BNE +
    LDA.l $004353 : AND #$FE : CMP #$FC : BNE +
    LDA.l !HTMPM : ORA #$20 : STA.l !HTMPM
+   LDA.l $004371 : CMP #$22 : BNE +
    LDA.l $004370 : CMP #$02 : BNE +
    LDA.l $004374 : CMP #$7F : BNE +
    LDA.l $004373 : AND #$FE : CMP #$FC : BNE +
    LDA.l !HTMPM : ORA #$80 : STA.l !HTMPM
+   LDA.l !HTMPM
    RTS

p2_hleave:             ; A8, field context: our HDMA stops writing P2's colours into own slot !HSLOT. If the game has loaded
    PHX : REP #$10     ; a palette there since (tracker != !HTRK, the value when P2 took it), the HDMA has been overwriting
    LDA.l !HSLOT : REP #$20 : AND #$0007 : TAX : SEP #$20   ; the game's load: load it again (NMI loader, tracker kept)
    LDA.l $7E1DEF,x : BEQ + : CMP.l !HTRK : BEQ +
    LDA.l !P2TRK : PHA : LDA.l !P2PID : PHA
    LDA.l $7E1DEF,x : STA.l !P2TRK : DEC : STA.l !P2PID
    PHB : LDA #$7E : PHA : PLB
    JSR p2_palload
    PLB
    PLA : STA.l !P2PID : PLA : STA.l !P2TRK
+   PLX
    RTS

p2_hfix:               ; A8: reload !HWRAP-1's own palette (tracker kept), clear !HWRAP
    PHX : REP #$10
    LDA.l !HWRAP : DEC : REP #$20 : AND #$0007 : TAX : SEP #$20
    LDA #$00 : STA.l !HWRAP
    LDA.l $7E1DEF,x : BEQ +
    LDA.l !P2TRK : PHA : LDA.l !P2PID : PHA
    LDA.l $7E1DEF,x : STA.l !P2TRK : DEC : STA.l !P2PID
    PHB : LDA #$7E : PHA : PLB
    JSR p2_palload
    PLB
    PLA : STA.l !P2PID : PLA : STA.l !P2TRK
+   PLX
    RTS

p2_hwd:                ; any context/size: watchdog, no table built for 20+ frames (menus, scenes off the field loop)
    PHP : SEP #$20
    LDA.l !HMODE : BEQ + : BMI +
    LDA.l $7E149A : SEC : SBC.l !HNMI : CMP #$14 : BCC +
    JSR p2_hwdo
+   PLP
    RTS

p2_hwdo:               ; A8, HMODE on: ours off (bits out of $0831, latched by the next NMI). C set instead if a wrap slot
    PHP                ; had to be cleaned first (a table with its own colours goes live at the next frame; call again)
    JSR p2_hmine : CMP #$A8 : BNE ++     ; the game has one of the channels now: no table work, ours off
    LDA.l !HWRAP : BEQ ++
    PHB : PHX : PHY : REP #$10
    LDA #$7F : PHA : PLB
    JSR p2_hclean                      ; the wrap slot's own colours back on lines 0-4, then off at the next check
    PLY : PLX : PLB
    PLP : SEC
    RTS
++  LDA.l !HMODE : CMP #$01 : BNE ++     ; own slot: $81 = off by the watchdog, the next build still sees it was
    LDA #$81 : BRA +++                  ; on that slot (p2_hleave can't load from here: any context)
++  LDA #$00
+++ STA.l !HMODE
    JSR p2_hmine : AND.l p2_hmask : EOR #$FF : AND.l $000831 : STA.l $000831
    PLP : CLC
    RTS

coop_fo:               ; JSL from C0:4643, the game's screen fade-out (C0:4641; every room load and scene change starts
    PHP                ; with it, while NMIs still run). P2's palette HDMA goes off now: the loads after it run with NMIs
    SEP #$20           ; off and the screen blanked, $420C keeps its last latched value, and our channels' $2121/$2122
    LDA.l !HMODE : BEQ .x : BMI .x     ; writes landed inside the game's CGRAM upload (byte-shifted BG colours, room 11)
    JSR p2_hwdo : BCC .x
    LDA.l $7E149A                      ; wrap slot: let the clean table go out (two NMIs; the fade itself waits on
-   CMP.l $7E149A : BEQ -              ; NMIs, so they run here), then ours off
    LDA.l $7E149A
-   CMP.l $7E149A : BEQ -
    JSR p2_hwdo
.x: PLP
    SEP #$20 : LDA #$00                ; displaced
    RTL

coop_ld:               ; JSL from the game's 9 field/scene loaders, at their LDA #$00 : STA $4200 (NMI off; the screen is
    PHP                ; blanked next and palettes/graphics load with NMIs off). Some start straight from the field without
    SEP #$20           ; the fade-out (w_ninjalord_end -> room 126): $420C still held our channels, whose $2121/$2122
    LDA 2,s : STA.l !LDID ; writes cut into the game's CGRAM writes (BG colours 0-3 garbage). Ours off as coop_fo, and $420C
    LDA.l !HMODE : BEQ .x : BMI .x     ; rewritten now from $0831 (without them): no NMI will latch it before the load
    JSR p2_hwdo : BCC +
    LDA.l $7E149A                      ; wrap slot: clean table out first (NMIs are still on here)
-   CMP.l $7E149A : BEQ -
    LDA.l $7E149A
-   CMP.l $7E149A : BEQ -
    JSR p2_hwdo
+   LDA.l $000831 : STA.l $00420C
.x: PLP
    LDA #$00 : STA.l $004200           ; displaced (M is 8-bit at every site)
    RTL

;
; coop_sp: JSL from the special-item pickup (C0:0E82, A8, DB = the script's: $10B8 is WRAM there). Only P1 can touch
; the item (P2's event probe fires exits only), so the +1 special goes to whoever needs it: with co-op on and P2 up
; (spawned, not downed), P2 gets it when P2 has fewer than P1 (or P1 is full at 5) and P2 isn't full; ties -> P1.
; Otherwise (co-op off, P2 down / not spawned) exactly the vanilla rule: P1 +1 unless already 5. State-only, so netplay-safe.
coop_sp:
    PHP
    REP #$20
    LDA.l !CO_FLAG : CMP #$02C0 : BNE .p1
    LDA.l !P2SIG : CMP #$A55A : BNE .p1
    LDA.l !CO_DOWN : BNE .p1
    SEP #$20
    LDA.l !CO_P2+2 : CMP #$05 : BCS .p1    ; P2 full
    LDA $10B8 : CMP #$05 : BEQ .p2         ; P1 full: P2
    CMP.l !CO_P2+2 : BCC .p1 : BEQ .p1     ; P1 <= P2: P1
.p2:
    LDA.l !CO_P2+2 : INC : STA.l !CO_P2+2 : STA.l !CB_P2+2
    PLP
    RTL
.p1:
    SEP #$20
    LDA $10B8 : CMP #$05 : BEQ +
    INC : STA $10B8
+   PLP
    RTL

p2_hclean:             ; A8 X16 DB=$7F: table = !HWRAP's own palette on lines 0-4 only; mode 3
    JSR p2_hbuf
    JSR p2_hpre
    JSR p2_hend
    LDA.l $7E149A : STA.l !HNMI
    LDA #$03
    JMP p2_hregs

p2_hpre:               ; A8 X16 DB=$7F: if !HWRAP: its own colours on lines 0-4 (counts 1), !HWRAP cleared. C set if emitted.
    LDA.l !HWRAP : BNE + : CLC : RTS
+   DEC : PHA : ASL #4 : ORA #$81 : STA.l !HADR
    PLA : REP #$20 : AND #$0007 : TAX : LDA.l $7E1DEF,x : AND #$00FF : DEC : ASL #5 : INC #2 : TAX : SEP #$20
    LDA #$01 : STA.l !HLC
    JSR p2_hgrp
    LDA #$00 : STA.l !HWRAP
    SEC
    RTS

p2_hwait:              ; A16 = lines (>= 1), X16 DB=$7F: harmless entries (the band slot's own colours 1-3) that wait A lines
-   CMP #$0080 : BCC +
    PHA : SEP #$20 : LDA #$7F : STA.l !HCNT : JSR p2_hadr : REP #$20 : LDA.l !HRX : TAX : SEP #$20 : JSR p2_hemit : REP #$20
    PLA : SEC : SBC #$007F : BRA -
+   SEP #$20 : STA.l !HCNT : JSR p2_hadr : REP #$20 : LDA.l !HRX : TAX : SEP #$20 : JSR p2_hemit
    RTS

p2_hregs:              ; A8 = mode; the table just built in buffer !HBUF goes live at the next frame
    STA.l !HMODE
    LDA #$03 : STA.l $004330 : LDA #$21 : STA.l $004331
    LDA #$02 : STA.l $004350 : STA.l $004370
    LDA #$22 : STA.l $004351 : STA.l $004371
    LDA #$7F : STA.l $004334 : STA.l $004354 : STA.l $004374
    REP #$20
    LDA.l !HBUF : AND #$0001 : XBA : CLC : ADC #$FC00 : STA.l $004332
    CLC : ADC #$0060 : STA.l $004352
    CLC : ADC #$0050 : STA.l $004372
    SEP #$20
    LDA.l !HBUF : EOR #$01 : AND #$01 : STA.l !HBUF
    LDA.l $000831 : ORA.l p2_hmask : STA.l $000831
    RTS

p2_hdma:               ; after p2_combat, before p2_draw. DB=$7E D=$1400; returns A16 X16
    PHB
    SEP #$20
    LDA.l !HMODE : AND #$7F : STA.l !HPM : LDA.l !HSLOT : STA.l !HPS   ; mode/slot before this build
    LDA #$7F : PHA : PLB
    LDA.l !P2PAL : STA.l !PDRAW
    LDA.l !HMODE : BEQ ++ : BMI ++
    JSR p2_hmine : CMP #$A8 : BEQ +   ; ours on, but the game has set up one of 3/5/7 since: ours off, theirs left alone
    LDA.l !HGAME : INC : BEQ +++ : STA.l !HGAME
+++ JSR p2_hoff
    BRL .done
++  LDA.l $000831 : AND.l p2_hmask : BEQ +
    BRL .done                         ; the game's own HDMA on 3/5/7: stay off (palmgr's periodic reload covers)
+   LDA.l $7E149A : STA.l !HNMI
    REP #$10
    LDA.l !P2PAL : CMP #$04 : BNE + : BRL .band
+   CMP #$08 : BCC + : BRL .off
+   STA.l !HSLOT
    LDA.l !HPM : CMP #$01 : BNE +     ; own slot taken now (or a new one): note the tracker the game had there
    LDA.l !HPS : CMP.l !HSLOT : BEQ ++
+   PHX : LDA.l !HSLOT : REP #$20 : AND #$0007 : TAX : SEP #$20 : LDA.l $7E1DEF,x : STA.l !HTRK : PLX
++  JSR p2_hbuf
    JSR p2_hpre                       ; a wrap slot to put back first: P2's lines move to 5-9
    JSR p2_hadr
    JSR p2_hp2x : REP #$20 : LDA.l !HPX : TAX : SEP #$20
    LDA #$01 : STA.l !HLC
    JSR p2_hgrp                       ; P2's colours on lines 0-4 (5-9)
    JSR p2_hend
    LDA #$01 : BRL .on
.band:                 ; kinds: top (y < 6), mid (6..170), bottom (171..223, wraps: P2's colours stay to the frame end and
    REP #$20           ; the slot's own come back on lines 0-4 of the next frame)
    LDA.l !P2Y : SEC : SBC.l $000067 : CLC : ADC.l !P2DY : STA.l !HSY   ; = p2_draw's screen y
    CLC : ADC #$0028 : CMP #$0108 : BCC + : BRL .off                  ; -40..223 only
+   LDA #$FFFF : STA.l !HB0                                             ; second range (rows 0..HB0) none
    LDA.l !HSY : BMI .top : CMP #$0006 : BCC .top
    CMP #$00AB : BCS .bot
    SEC : SBC #$0008 : STA.l !HLO : CLC : ADC #$003F : STA.l !HHI : BRA .scan   ; rows y-8 .. y+55
.top:
    LDA #$0000 : STA.l !HLO : LDA.l !HSY : CLC : ADC #$0037 : STA.l !HHI : BRA .scan
.bot:
    SEC : SBC #$0008 : STA.l !HLO : LDA #$00FF : STA.l !HHI
    LDA #$000C : STA.l !HB0                                             ; + rows 0..12 (the restore lines)
.scan:
    SEP #$20
    JSR p2_hscan
    LDA.l !HMODE : CMP #$02 : BNE +
    LDA.l !HSLOT : JSR p2_hcand : BCS .got
+   LDY #$0000
-   TYX : LDA.l p2_ordh,x : BPL + : BRL .none
+   PHY : JSR p2_hcand : PLY : BCS .got
    INY : BRA -
.got:
    STA.l !HSLOT
    REP #$20
    AND #$0007 : TAX
    LDA.l $7E1DEF,x : AND #$00FF : DEC : ASL #5 : INC #2 : STA.l !HRX
    SEP #$20
    LDA.l !HWRAP : BEQ ++                 ; a wrap slot from last tick still to put back on lines 0-4:
    REP #$20 : LDA.l !HSY : BMI .cl : CMP #$000B : BCC .cl : SEP #$20   ; top: no room
    LDA.l !HSY : CMP #$AB : BCC ++        ; mid: fits after it
    LDA.l !HWRAP : DEC : CMP.l !HSLOT : BEQ ++   ; bottom: only if it's the same slot (its own lines 0-4 do it)
.cl:
    SEP #$20
    LDA.l !P2PAL : STA.l !PDRAW           ; this tick: put it back only, P2 on P1's palette
    JSR p2_hclean
    BRL .done
++  LDA.l !HSLOT : STA.l !PDRAW
    JSR p2_hbuf
    REP #$20 : LDA.l !HSY : BMI .btop : CMP #$0006 : BCC .btop : CMP #$00AB : BCS .bbot
    SEP #$20                                                    ; mid
    JSR p2_hpre : REP #$20 : LDA.l !HSY : BCC + : SBC #$0005      ; (C set: lines 0-4 used, wait from line 5)
+   SEC : SBC #$0005 : JSR p2_hwait                              ; lead-in: the slot's own colours 1-3 (no change)
    JSR p2_hadr : JSR p2_hp2x : REP #$20 : LDA.l !HPX : TAX : SEP #$20
    LDA #$31 : STA.l !HLC : JSR p2_hgrp                          ; P2's colours on lines y-5..y-1; the 5th waits 49 lines
    JSR p2_hadr : REP #$20 : LDA.l !HRX : TAX : SEP #$20
    LDA #$01 : STA.l !HLC : JSR p2_hgrp                          ; the slot's own colours back on lines y+48..y+52
    BRL .fin
.btop:
    SEP #$20
    JSR p2_hadr : JSR p2_hp2x : REP #$20 : LDA.l !HPX : TAX : SEP #$20
    LDA.l !HSY : CLC : ADC #$2C : STA.l !HLC : JSR p2_hgrp       ; P2's colours on lines 0-4; the 5th waits to y+48
    JSR p2_hadr : REP #$20 : LDA.l !HRX : TAX : SEP #$20
    LDA #$01 : STA.l !HLC : JSR p2_hgrp
    BRL .fin
.bbot:
    SEP #$20
    LDA #$00 : STA.l !HWRAP
    JSR p2_hadr : REP #$20 : LDA.l !HRX : TAX : SEP #$20
    LDA #$01 : STA.l !HLC : JSR p2_hgrp                          ; the slot's own colours on lines 0-4 (last frame's P2 out)
    REP #$20 : LDA.l !HSY : SEC : SBC #$000A : JSR p2_hwait      ; wait to line y-5
    JSR p2_hadr : JSR p2_hp2x : REP #$20 : LDA.l !HPX : TAX : SEP #$20
    LDA #$01 : STA.l !HLC : JSR p2_hgrp                          ; P2's colours on lines y-5..y-1, kept to the frame end
    JSR p2_hend
    LDA.l !HSLOT : INC : STA.l !HWRAP
    LDA #$02 : BRA .on
.fin:
    JSR p2_hend
    LDA #$00 : STA.l !HWRAP
    LDA #$02
.on:                   ; A8 = mode
    JSR p2_hregs
    LDA.l !HPM : CMP #$01 : BNE .done                   ; was on an own slot that it isn't on now: (the new table is
    LDA.l !HMODE : CMP #$01 : BNE + : LDA.l !HPS : CMP.l !HSLOT : BEQ .done   ; already latched for the next frame)
+   LDA.l !HSLOT : PHA : LDA.l !HPS : STA.l !HSLOT
    JSR p2_hleave
    PLA : STA.l !HSLOT
    BRA .done
.none:
.off:
    SEP #$20
    LDA.l !HWRAP : BEQ +                  ; put the wrap slot back first (table on lines 0-4), off next tick
    JSR p2_hclean
    BRA .done
+   JSR p2_hoff
.done:
    PLB
    REP #$30
    RTS

p2_hcand:              ; A8 = slot -> C set (A = slot) if the band may use it. Uses X.
    STA.l !HTMP2
    REP #$20 : AND #$0007 : TAX : SEP #$20
    LDA.l !HBLK : AND.l p2_bit,x : BNE .no
    CPX #$0005 : BCC +
    LDA.l $000950 : ORA.l $000951 : BNE .no      ; C8 boss up: its sprites (slots 5-7) come after this hook
+   LDA.l $7E1DEF,x : BEQ .no                     ; no palette recorded there: nothing to put back
    LDA.l !HTMP2 : SEC
    RTS
.no:
    CLC
    RTS

p2_hbuf:               ; A8 X16: write pointers to the idle buffer
    REP #$20
    LDA.l !HBUF : AND #$0001 : XBA : CLC : ADC #$FC00 : STA.l !HY3
    CLC : ADC #$0060 : STA.l !HY5
    SEP #$20
    RTS
p2_hadr:               ; A8: !HADR = CGRAM address of !HSLOT's colour 1
    LDA.l !HSLOT : ASL #4 : ORA #$81 : STA.l !HADR
    RTS
p2_hp2x:               ; A8 X16: !HPX = P2's palette, colour 1 offset
    REP #$20 : JSR p2_palid : AND #$00FF : ASL #5 : INC #2 : STA.l !HPX : SEP #$20
    RTS
p2_hgrp:               ; A8 X16 (DB=$7F): 5 entries, colours 1-15 from C8:D000+X (X = colour 1), counts 1,1,1,1,!HLC
    LDA #$05 : STA.l !HG
-   LDA #$01 : STA.l !HCNT
    LDA.l !HG : CMP #$01 : BNE +
    LDA.l !HLC : STA.l !HCNT
+   JSR p2_hemit
    LDA.l !HADR : CLC : ADC #$03 : STA.l !HADR
    REP #$20 : TXA : CLC : ADC #$0006 : TAX : SEP #$20
    LDA.l !HG : DEC : STA.l !HG : BNE -
    RTS
p2_hemit:              ; A8 X16 (DB=$7F): one entry on each channel: count !HCNT, colours X, X+2, X+4 at !HADR..+2
    REP #$20 : LDA.l !HY3 : TAY : SEP #$20
    LDA.l !HCNT : STA $0000,y
    LDA.l !HADR : STA $0001,y : STA $0002,y
    LDA.l $C8D000,x : STA $0003,y
    LDA.l $C8D001,x : STA $0004,y
    REP #$20 : TYA : CLC : ADC #$0005 : STA.l !HY3
    LDA.l !HY5 : TAY : SEP #$20
    LDA.l !HCNT : STA $0000,y : STA $0050,y
    LDA.l $C8D002,x : STA $0001,y
    LDA.l $C8D003,x : STA $0002,y
    LDA.l $C8D004,x : STA $0051,y
    LDA.l $C8D005,x : STA $0052,y
    REP #$20 : TYA : CLC : ADC #$0003 : STA.l !HY5 : SEP #$20
    RTS
p2_hend:               ; A8 (DB=$7F): end markers
    REP #$20 : LDA.l !HY3 : TAY : SEP #$20
    LDA #$00 : STA $0000,y
    REP #$20 : LDA.l !HY5 : TAY : SEP #$20
    LDA #$00 : STA $0000,y : STA $0050,y
    RTS

p2_hscan:              ; A8 X16: !HBLK = palettes of visible game sprites on rows [HLO, HHI] or [0, HB0]
    LDA #$00 : STA.l !HBLK
    LDX #$0000 : TXY
-   TXA : AND #$0C : BNE +
    PHX : TYX : LDA.l $7E2200,x : PLX : STA.l !HPHI : INY
+   LDA.l !HPHI : AND #$03 : STA.l !HB2
    LDA.l !HPHI : LSR #2 : STA.l !HPHI
    LDA.l !HB2 : LSR : BCC +             ; x bit 8: only 241+ (wraps into column 0) is on screen
    LDA.l $7E2000,x : CMP #$F1 : BCS + : BRL .nx
+   LDA.l $7E2003,x : LSR : BCC +        ; P2's own tiles (and their stale copies) don't count
    LDA.l $7E2002,x : CMP #$88 : BCC +++
    CMP #$90 : BCS + : BRL .nx
+++ CMP #$66 : BEQ .nx2 : CMP #$68 : BEQ .nx2 : CMP #$6C : BEQ .nx2 : CMP #$6E : BNE + : .nx2 : BRL .nx
+   REP #$20
    LDA.l $7E2001,x : AND #$00FF : STA.l !HTMP          ; y
    LDA.l !HB2 : AND #$0002 : ASL #2 : CLC : ADC #$0008 : CLC : ADC.l !HTMP : STA.l !HTMP2   ; y+h
    LDA.l !HHI : CMP.l !HTMP : BCC +                    ; HHI >= y
    LDA.l !HLO : CMP.l !HTMP2 : BCC .blk                ; and HLO < y+h
+   LDA.l !HB0 : BMI +                                  ; rows 0..HB0
    CMP.l !HTMP : BCS .blk
+   LDA.l !HTMP2 : CMP #$0101 : BCC .nb                 ; wraps past 256 into the top rows?
    SEC : SBC #$0100 : STA.l !HTMP2
    LDA.l !HB0 : BPL .blk                               ; (any top range: the wrapped part starts at row 0)
    LDA.l !HLO : CMP.l !HTMP2 : BCC .blk
.nb:
    SEP #$20
    BRA .nx
.blk:
    SEP #$20
    LDA.l $7E2003,x : LSR : AND #$07
    PHX : REP #$20 : AND #$0007 : TAX : SEP #$20 : LDA.l p2_bit,x : PLX
    ORA.l !HBLK : STA.l !HBLK
.nx:
    INX #4 : CPX #$0200 : BCS + : BRL -
+   RTS

; ---- per tick: movement, collision, leash, animation ---------------------------------------
p2_tick:
    REP #$30
    LDA.l $00421A : XBA : AND #$0030 : CMP #$0030 : BNE +   ; pad 2 Select+Start: P2 leaves (co-op off until Start again)
    LDA.l !CB_FLAG : CMP #$02C0 : BNE ++         ; the backup only if it's still ours (the field reuses $1D40)
    LDA #$0000 : STA.l !CB_FLAG
++  JSR p2_palrel                 ; a borrowed palette slot goes back to the game
    JSR p2_hoff
    JSR p2_tintoff                 ; P2's special tint (if running) off
    LDA #$0000 : STA.l !SPA
    LDA #$0000 : STA.l !CO_FLAG : STA.l !P2SIG : STA.l !DOWN
    PLA                            ; drop p2_tick's return: skip combat/draw this frame
    BRL p2_field_left
+
    LDA $0815 : SEC : SBC.l !P1LX : BPL + : EOR #$FFFF : INC   ; P1 jumped > 48 px since last tick (room exit,
+   CMP #$0030 : BCS .jump                                     ; warp): P2 respawns next to P1, back up
    LDA $0817 : SEC : SBC.l !P1LY : BPL + : EOR #$FFFF : INC
+   CMP #$0030 : BCC .nojump
.jump:
    JSR p2_tintoff                            ; room change: P2's special tint (if any) ends here
    LDA #$0000 : STA.l !SPA
    STA.l !P2SIG                              ; regroup on P1; keep DOWN (stays downed)
    STA.l !HPMK : STA.l !HPMK+2 : STA.l !HPMK+4 : STA.l !HPMK+6
.nojump:
    LDA $0815 : STA.l !P1LX
    LDA $0817 : STA.l !P1LY
    LDA.l !P2SIG : CMP #$A55A : BEQ +
    JSR p2_spawn
+   JSR p2_palmgr          ; P2's own palette: keep, hand back, or (re)pick, every tick
    REP #$30
    LDA.l !DOWN : BEQ .up
    JSR p2_downed
    BCC .up                        ; revived this tick
    LDA.l !P2FAC : AND #$000F : CMP #$0009 : BCC + : LDA #$0005
+   STA.l !P2T2                    ; hold the facing's frame
    LDA #$0001 : STA !T+$04
    JSR p2_anim                    ; downed: stay put (no leash), so P1 can walk off and come back to revive
    RTS
.up:
    LDA.l !SPA : BEQ .nopose        ; special: hold the hero's own special-attack anim (P1's: C0:9AF2/BAA8/D096 set
    LDA.l !P2HO : TAX : LDA.l p2_spanim,x : AND #$00FF : STA.l !P2T2   ; $14DC = $45/$44/$30), no move/swing
    LDA #$0000 : STA !T+$04
    BRL .leash
.nopose:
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
    LDA $0815 : SEC : SBC.l !P2X : JSR p2_abs : CMP #!REVR : BCS .away
    LDA $0817 : SEC : SBC.l !P2Y : JSR p2_abs : CMP #!REVR : BCS .away
    LDA.l !TRARM : AND #$00FF : BNE .still     ; regrouped on top of P1: wait until they walk off
    BRA .rev
.away:
    SEP #$20 : LDA #$00 : STA.l !TRARM : REP #$20
    BRA .still
.rev:
    LDA #$0000 : STA.l !DOWN
    SEP #$20 : STA.l !TRARM : REP #$20
    SEP #$20
    LDA.l !CO_P2+1 : LSR : BNE + : INC
+   STA.l !CO_P2
    REP #$20
    LDA #$0078 : STA.l !INV
    LDA #$0010 : STA.l !P2BLK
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
    LDA.l !SPA : BEQ .nospa        ; special pose / tint timeline (runs even if downed, so the tint always stops)
    DEC : STA.l !SPA
    CMP.w #!SPTON : BNE +
    JSR p2_tinton
    BRA .nospa
+   CMP #$0000 : BNE .nospa
    JSR p2_tintoff
.nospa:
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
    LDA.l !SPA : BNE .spx
    SEP #$20
    LDA.l !CO_P2+2 : BEQ .sp8
    DEC : STA.l !CO_P2+2 : STA.l !CB_FLAG+5
    REP #$20
    LDA.w #!SPDLY : STA.l !SPT
    LDA.w #!SPDLY+30 : STA.l !INV
    LDA #$0010 : STA.l !P2BLK
    LDA.w #!SPLEN : STA.l !SPA
.sp8:
    REP #$20
.spx:
    LDA.l $00421A : XBA : AND #$00C0 : STA !T+$00   ; pad 2: B / Y (JOY2H)
    LDA.l !PPAD : EOR #$FFFF : AND !T+$00 : STA !T+$02
    LDA !T+$00 : STA.l !PPAD
    LDA.l !SPA : BEQ + : LDA #$0000 : STA !T+$02
+   ; no new swing during the special pose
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

p2_tinton:             ; A16 X16 (D=$1400 DB=$7E): the game's special screen tint (inline copy of C0:C7D7) in P2's
    SEP #$20               ; hero colours, pulsed by the game itself (C0:C826, every frame). Not if P1's special
    LDA.l $7E10BE : ORA.l $7E14E3 : BNE .x   ; ($10BE) or any tint is already running.
    REP #$20
    LDA.l !P2HO : INC : STA.l !T+$0E : ASL : CLC : ADC.l !T+$0E : TAX   ; (hero 1-3) * 3 into C0:C804
    SEP #$20
    LDA.l $C0C804,x : STA.l $7E14E9
    LDA.l $C0C805,x : STA.l $7E14EA
    LDA.l $C0C806,x : STA.l $7E14EB
    LDA #$00 : STA.l $7E14E6 : STA.l $7E14E7 : STA.l $7E14E8 : STA.l $7E14E4
    LDA #$01 : STA.l $7E14E3 : STA.l !SPTN
.x: REP #$20
    RTS

p2_tintoff:            ; any context/size: stop the tint if P2 started it (inline C0:C81C) and P1's special hasn't
    PHP : SEP #$20         ; taken it over since (then P1's own end stops it)
    LDA.l !SPTN : BEQ .x
    LDA #$00 : STA.l !SPTN
    LDA.l $7E10BE : BNE .x
    LDA #$00 : STA.l $7E14E3
    LDA.l $7E0866 : STA.l $002132      ; fixed colour back to the game's own last values (its shadows; C0:C81C writes $E0:
    LDA.l $7E0867 : STA.l $002132      ; the same, the shadows are $E0,0,0 in 122 of 124 saved field states)
    LDA.l $7E0868 : STA.l $002132
.x: PLP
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
    LDA #$0010 : STA.l !P2BLK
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
    LDA.l !P2NEW : BPL +              ; first upload queued on an earlier tick: out once the NMI has emptied the 3 entries
    SEP #$20 : LDA $1581+10 : ORA $1581+20 : ORA $1581+30 : REP #$20 : BNE +
    LDA #$0000 : STA.l !P2NEW
+   LDA.l !P2DRT : BNE + : BRL .nodma
+   SEP #$20
    LDA $1581+10 : ORA $1581+20 : ORA $1581+30 : BEQ + : BRL .nodma
+   ; slots busy: next tick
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
    LDA.l !P2NEW : BEQ .nodma : ORA #$8000 : STA.l !P2NEW   ; first upload queued
.nodma:
    REP #$30
    LDA.l !P2NEW : BEQ +++            ; just (re)spawned: not drawn until the first upload has gone out (queued, and the
    INC : STA.l !P2NEW                ; game's NMI has consumed the three entries; that can take several frames), at most
    AND #$7FFF : CMP #$000C : BCS ++  ; 12 ticks (then the old tiles are drawn as before)
    RTS
++  LDA #$0000 : STA.l !P2NEW
+++
    ; Keep drawing the last uploaded tiles while a new frame waits in the DMA
    ; queue (!P2DRT). Hiding here made P2 vanish for 1-3 frames on every facing
    ; or anim change.
    LDA.l !P2BLK : BEQ +              ; two isolated hides, 4 frames apart,
    DEC : STA.l !P2BLK                ; at 11 and 15 ticks after i-frames
    CMP #$0005 : BEQ .blink           ; (same feel as vanilla P1). !INV itself
    CMP #$0001 : BEQ .blink           ; is not used for visibility.
+   LDA.l !DOWN : BEQ +                           ; downed blink, off the NMI counter ($149A): !DOWN freezes in dialogue and a
    LDA.l $7E149A : AND #$0008 : BEQ + : RTS      ; freeze on the 'off' phase left P2 invisible for the whole scene
+   BRA .show
.blink:
    RTS
.show:
    LDA.l !P2X : SEC : SBC $0069 : CLC : ADC.l !P2DX : STA !S+$F0   ; screen x
    LDA.l !P2Y : SEC : SBC $0067 : CLC : ADC.l !P2DY : STA !S+$F2   ; screen y
    SEP #$20
    LDA.l !PDRAW : ASL : ORA #$21 : STA !S+$F4                      ; attr (own slot, band slot or P1's 4)
    REP #$20
    LDY #$0000
-   TYX
    LDA !S+$F0 : CLC : ADC.l p2_ox,x : STA !S+$F6
    LDA !S+$F2 : CLC : ADC.l p2_oy,x : STA !S+$F8
    LDA.l p2_tile,x : STA !S+$FA
    SEP #$20 : LDA !S+$F4 : STA !S+$FB : REP #$20                    ; feet/shadow ($66/$68) too: P1's are in P1's own palette
    LDA #$0002 : STA !S+$FC                                         ; large
    CPY #$000C : BCC +                                              ; $66/$68 = the shared shadow tiles (Sara/Ryo):
    LDA $1430 : AND #$00FF : CMP #$0001 : BEQ ++                    ; with P1 Hornisse (no shadow) they hold other
+   JSR p2_put                                                      ; Hornisse graphics: not drawn under P2 then
++  INY : INY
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
p2_spanim:  db $45,$44,$30  ; hero's special-attack anim id (P1's $14DC during C0:9AF2 / BAA8 / D096)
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
+   LDA $0825 : AND #$00FF : STA.l !P2T0          ; step (as C0:3385)
    ; coop-sep guard: P1 less than 8 px from the screen edge on the scroll axis (P2 pushed the camera and P1 then left
    ; the map's scroll band $0811..$0813, where C0:3320 does nothing): scroll back toward P1, inside the camera range
    ; the vanilla follow can produce ($0811-$30 .. $0813-$78 vertical / $0813-$B0 horizontal).
    SEP #$20 : LDA $007B : REP #$20 : BNE .gh
    LDA $0817 : SEC : SBC $0067 : BMI .gup : CMP #$0008 : BCC .gup
    CMP #$00A9 : BCS + : BRL .gdone
+   LDA $0813 : SEC : SBC #$0078 : SEC : SBC.l !P2T0 : CMP $0067 : BPL + : BRL .gdone
+   LDA $0067 : CLC : ADC.l !P2T0 : STA $0067
    LDX #$0003 : BRL .vset
.gup:
    LDA $0811 : SEC : SBC #$0030 : CLC : ADC.l !P2T0 : CMP $0067 : BEQ + : BMI + : BRL .gdone
+   LDA $0067 : SEC : SBC.l !P2T0 : BPL + : BRL .gdone
+   STA $0067
    LDX #$0001 : BRL .vset
.gh:
    LDA $0815 : SEC : SBC $0069 : BMI .glf : CMP #$0008 : BCC .glf
    CMP #$00D9 : BCC .gdone
    LDA $0813 : SEC : SBC #$00B0 : SEC : SBC.l !P2T0 : CMP $0069 : BMI .gdone
    LDA $0069 : CLC : ADC.l !P2T0 : STA $0069
    LDX #$0002 : BRL .hset
.glf:
    LDA $0811 : SEC : SBC #$0030 : CLC : ADC.l !P2T0 : CMP $0069 : BEQ + : BPL .gdone
+   LDA $0069 : SEC : SBC.l !P2T0 : BMI .gdone : STA $0069
    LDX #$0004 : BRL .hset
.gdone:
    LDA.l !DOWN : BEQ + : BRL .x                  ; a downed P2 doesn't drag the camera
+   SEP #$20 : LDA $007B : REP #$20 : BEQ + : BRL .h
+   ; ---- vertical
    ; coop-sep: was "P2 inside the scroll band $0811..$0813"; now the camera itself must stay in the range the vanilla
    ; follow can produce ($0811-$30 .. $0813-$78 / $0813-$B0), so a P2 past the band (e.g. at an exit row at the map
    ; end) can still pull a camera that P1 left short of its end value.
    LDA.l !P2Y : SEC : SBC $0067 : BMI .up : CMP #$0030 : BCC .up
    CMP #$0078 : BCS + : BRL .x
+   LDX #$0001 : JSR p2_camlim                                          ; A = P1's low limit ($30, or $08 if P2 walks down)
    STA.l !P2T1
    LDA $0817 : SEC : SBC $0067 : SEC : SBC.l !P2T0 : BPL + : BRL .x   ; P1 stays in the vanilla deadzone, or (coop-sep)
+   CMP.l !P2T1 : BCS + : BRL .x                                        ; on screen while P2 walks on (see coop_cam*)
+   LDA $0813 : SEC : SBC #$0078 : SEC : SBC.l !P2T0 : CMP $0067 : BPL + : BRL .x
+   LDA $0067 : CLC : ADC.l !P2T0 : STA $0067
    LDX #$0003 : BRA .vset
.up:
    LDX #$00FF : JSR p2_camlim : CLC : ADC #$0078 : STA.l !P2T1                     ; $78, or $A9 if P2 walks up
    LDA $0817 : SEC : SBC $0067 : CLC : ADC.l !P2T0 : CMP.l !P2T1 : BCC + : BRL .x   ; P1 stays in the deadzone / on screen
+   LDA $0811 : SEC : SBC #$0030 : CLC : ADC.l !P2T0 : CMP $0067 : BEQ + : BMI + : BRL .x
+   LDA $0067 : SEC : SBC.l !P2T0 : BPL + : BRL .x
+   STA $0067
    LDX #$0001
.vset:
    LDA $0817 : SEC : SBC $0067
    SEP #$20 : STA $0807
    BRL .cp
.h: ; ---- horizontal
    LDA.l !P2X : SEC : SBC $0069 : BMI .lf : CMP #$0030 : BCC .lf
    CMP #$00B0 : BCS + : BRL .x
+   LDX #$0101 : JSR p2_camlim : STA.l !P2T1
    LDA $0815 : SEC : SBC $0069 : SEC : SBC.l !P2T0 : BPL + : BRL .x
+   CMP.l !P2T1 : BCS + : BRL .x
+   LDA $0813 : SEC : SBC #$00B0 : SEC : SBC.l !P2T0 : CMP $0069 : BPL + : BRL .x
+   LDA $0069 : CLC : ADC.l !P2T0 : STA $0069
    LDX #$0002 : BRA .hset
.lf:
    LDX #$01FF : JSR p2_camlim : CLC : ADC #$00B0 : STA.l !P2T1                     ; $B0, or $D9 if P2 walks left
    LDA $0815 : SEC : SBC $0069 : CLC : ADC.l !P2T0 : CMP.l !P2T1 : BCC + : BRL .x
+   LDA $0811 : SEC : SBC #$0030 : CLC : ADC.l !P2T0 : CMP $0069 : BEQ + : BMI + : BRL .x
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
; coop-sep: limit for P1 when P2 scrolls. X low byte = the pad-2 direction component that walks toward the edge
; (1 / $FF), X high byte = axis (0 = y: p2_dytab, 1 = x: p2_dxtab). Low-side scrolls (down/right) get A = $30 (vanilla
; deadzone) or $08 (P2 walks that way); high-side scrolls (up/left) get A = 0 or $31 / $29, added to $78 / $B0 by the
; caller ($A9 / $D9): P1 then only has to stay on screen with an 8 px margin. coop_cam* keeps C0:3320 from scrolling back.
p2_camlim:             ; A16 X16
    TXA : STA !T+$0C
    LDA.l $00421A : XBA : AND #$000F : TAX
    LDA !T+$0C : AND #$FF00 : BNE +
    LDA.l p2_dytab,x : BRA ++
+   LDA.l p2_dxtab,x
++  EOR !T+$0C : AND #$00FF : BNE .no         ; not walking toward that edge
    LDA !T+$0C : AND #$00FF : CMP #$0001 : BNE +
    LDA #$0008 : RTS
+   LDA !T+$0C : AND #$FF00 : BNE +
    LDA #$0031 : RTS                          ; $78 + $31 = $A9
+   LDA #$0029 : RTS                          ; $B0 + $29 = $D9
.no:
    LDA !T+$0C : AND #$00FF : CMP #$0001 : BNE +
    LDA #$0030 : RTS
+   LDA #$0000 : RTS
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
!SVX   = $7FF1C0      ; scratch for the distance
!SVY   = $7FF1C2
!TGT   = $7FF1C4      ; 7 bytes: slot n's target this tick (0 = P1, 1 = P2), for QA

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

; The pair is set by JSLs that RETURN before the AI runs, so C1:0229-0237 stay the vanilla JSR $0917 / $0FA4 /
; $0269 / $3D18 / $598B. (c9f8a03-9441eb1 JML'd from C1:0229 and replayed those five calls as a PEA return chain:
; with five return addresses stacked at once, a routine that drops its own return to abort the rest of the object
; update resumed the chain instead. Co-op OFF, deterministic: the Vampierre intro (room 23) hung on the fade after
; Gostelo's "I'll prepare it at once", NMI stopped, black screen.)
;   C1:0203 LDA $000048,x (A8): every path from the live-enemy checks into C1:0229 runs it -> JSL sep_ai (redoes it)
;   C1:46EB / C1:4A2B STZ $1801 : STZ $1803 (A16, loop init of the two scripted loops, every frame) -> JSL sep_s1
org $C10203
    JSL sep_ai
org $C146EB
    JSL sep_s1
    NOP #2
org $C14A2B
    JSL sep_s1
    NOP #2

org $FEC100
sep_ai:                ; from C1:0203. A8 X16, X = object; DB = $00. Out: A = $0048,x (flags as LDA), X/Y kept
    PHP
    REP #$30
    PHA
    LDA.l !CO_FLAG : CMP #$02C0 : BEQ .on
.p1:
    LDA.l $7E0815 : STA.l $7E0000+!TX
    LDA.l $7E0817 : STA.l $7E0000+!TY
    BRL .out
.on:
    LDA.l !P2SIG : CMP #$A55A : BNE .p1
    PHY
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
    PHX : TYX : SEP #$20 : LDA #$00 : STA.l !TGT,x : REP #$20 : PLX
    PLY
    BRL .p1
.p2:
    PHX : TYX : SEP #$20 : LDA #$01 : STA.l !TGT,x : REP #$20 : PLX
    PLY
    LDA.l !P2X : STA.l $7E0000+!TX
    LDA.l !P2Y : STA.l $7E0000+!TY
.out:
    PLA
    PLP                ; A8 X16 as at C1:0203
    LDA.l $000048,x    ; the displaced instruction
    RTL
sep_s1:                ; from C1:46EB / C1:4A2B, A16: STZ $1801 : STZ $1803, target = P1; A and P kept
    STZ $1801 : STZ $1803
    PHP : PHA
    LDA.l $7E0815 : STA.l $7E0000+!TX
    LDA.l $7E0817 : STA.l $7E0000+!TY
    PLA : PLP
    RTL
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
!BTGT  = $7FF1CB      ; boss target this tick (0 = P1, 1 = P2), for QA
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

; coop-sep: P2 triggers room exits (mid-frame hooks: this track is NOT cycle-identical to v1.2.2 with co-op off).
; The hero tick (C0:3187 -> chain C0:FF26) runs the event probe C0:365A on ($0821,$0823) = P1 (x+8, y+32):
; it walks the room's event list (C3:[room*2]) and dispatches through four JMP (table,x):
;   row/column events  C0:3994 (table 3997, vertical maps) / C0:3DD0 (3DD3, horizontal): 0 = exit (468B -> 450E),
;                      1 = object trigger (3E4F -> C1:47DB), 2 = field script (0D70)
;   tile events        C0:39AA (39AD) / C0:3DE6 (3DE9): 0 = exit at a tile (4594/44DA), 1 = exit in a rect (4477),
;                      2 = 2B45/27B6, 3/7 = none, 4 = object trigger (3E1B), 5 = slow ground (3E10), 6 = script at a tile (0D3F -> 0D70)
; The exit itself (C0:450E) loads the room, puts P1 at the entry point, resets the stack and jumps to the main loop.
; P2: before P1's probe, the same probe is run with P2's position in $0815/$0817 (then restored) and !XPRB = $A55A;
; the four dispatch sites go through coop_disp*, which in that mode only lets exit types through (row types 0/2,
; tile types 0/1/6; 2 and 6 are script triggers, filtered to exit scripts by coop_scr). So P2 fires exits and
; nothing else (no object triggers, dialogue-only scripts, slow ground, tile type 2).
; If an exit fires the probe never returns: !XPRB is still set at the next tick -> P2 respawns next to P1.
; Conditions: co-op on, P2 spawned, up, hero visible, pad-2 d-pad held, and armed: P2 has been >= 16 px away from its
; spawn point (P2 spawns at P1+16 right after a room change, possibly on the way back; holding the d-pad through
; the fade must not bounce the party back).
; =============================================================================================
org $C0FF29            ; chain (options.asm): JSR $365A
    JSR coop_ev
org $C0FF48            ; free zeros in C0 ($FF48-$FF55)
coop_ev:
    JSL coop_pre       ; sets up P2's probe; if there is none it does not come back (-> C0:365A, P1's probe)
coop_ev2:
    JSR $365A          ; P2's probe (exits only), at the 1P game's stack depth + 2
    JSL coop_post      ; never comes back: -> coop_ev2 (2nd step), C0:365A (P1's probe) or C0:FF32 (RTS)
assert pc() <= $C0FF56

org $C03DCB            ; AND #$00FF : ASL : TAX : JMP ($3DD3,x)
    JML coop_disp_hr : NOP #4
org $C03DE1            ; AND #$00FF : ASL : TAX : JMP ($3DE9,x)
    JML coop_disp_ht : NOP #4
org $C0398F            ; AND #$00FF : ASL : TAX : JMP ($3997,x)
    JML coop_disp_vr : NOP #4
org $C039A5            ; AND #$00FF : ASL : TAX : JMP ($39AD,x)
    JML coop_disp_vt : NOP #4

macro disp(tbl, allow)  ; A16 X16, A = event type (high byte junk), PHP of the caller on the stack
    AND #$00FF : ASL : TAX
    LDA.l !XPRB : CMP #$A55A : BNE +
    LDA.l <allow>,x : BNE +
    SEP #$20
    JML $C04508        ; LDA #$00 : PLP : RTS  ("no match")
+   SEP #$20 : LDA #$C0 : PHA : REP #$20
    LDA.l <tbl>,x : DEC : PHA
    RTL                ; -> C0:handler, M=0 as at the original JMP
endmacro

org $C00D70            ; script trigger (row type 2, tile type 6): SEP #$20 : LDA $00A8 (: BNE $0D87)
    JML coop_scr
    NOP

org $FED000
coop_disp_hr: %disp($C03DD3, coop_allow_r)
coop_disp_ht: %disp($C03DE9, coop_allow_t)
coop_disp_vr: %disp($C03997, coop_allow_r)
coop_disp_vt: %disp($C039AD, coop_allow_t)
coop_allow_r: dw 1,0,1,0                 ; row events P2 may fire: exit, script (exit scripts only, see coop_scr)
coop_allow_t: dw 1,1,0,0,0,0,1,0         ; tile events: exit at tile, exit in rect, script
    dw 0,0,0,0,0,0,0,0

; C0:0D70 starts the field script [$9F],y (id; table $7FCE00, bank E1/E2/E3 by $0405) unless $A8 (a script row was
; matched last tick) or it is the current one ($0865). Scripts are generic: room changes (op $10 room,?,x8,y8,?,?),
; dialogue (op $01), flag branches (op $09 flag,script), door tile animation (op $24 ... $FF)... In P2's probe only
; an EXIT script may start: after any number of leading op-$09 branches / op-$24 door animations / op $18 / op-$06
; gotos (followed, 2 hops) the next op is $10 (room, $0064, x/8, y/8, facing)
; (forest maze exits: B4 = 09 1B C7 09 1A B8 10 71 00 0E 06 05; house door BE = 24 .. FF 09 1B EF 09 1A C2 18 06 C1,
; C1 = 10 0C 00 0E 14 01 + the cutscene inside the house). (A branch taken to a dialogue script still shows it, as it
; would for P1.) P1's own position is put back first, so the script never sees P1 at P2's spot; $A8 is ignored
; (it is P1's edge state): the $0865 compare is what stops a refire.
coop_scr:              ; M=0 from the dispatch (or M=1 via tile type 6); Y -> script id
    REP #$20
    LDA.l !XPRB : CMP #$A55A : BEQ .p2
    SEP #$20
    LDA $00A8
    JML $C00D75        ; BNE $0D87 ...
.p2:
    PHY : PHX
    LDA $28 : PHA : LDA $2A : PHA
    LDA [$9F],y : AND #$00FF : ASL : TAX
    LDA.l $7FCE00,x : STA $28
    SEP #$20
    LDA $0405 : BEQ .e1 : CMP #$02 : BEQ .e2
    LDA #$E3 : BRA .b
.e1: LDA #$E1 : BRA .b
.e2: LDA #$E2
.b: STA $2A
    LDA #$00 : STA.l !T+$0C
    LDY #$0001         ; past the id byte
.lp:
    LDA [$28],y : CMP #$10 : BEQ .yes
    CMP #$09 : BEQ .s3
    CMP #$18 : BNE + : INY : BRA .lp     ; op $18: STZ $0865
+   CMP #$06 : BEQ .s6
    CMP #$24 : BNE .no
-   INY : CPY #$0040 : BCS .no    ; op $24 (door tiles): data up to $FF
    LDA [$28],y : CMP #$FF : BNE -
    INY : BRA .lp
.s3:
    INY : INY : INY : CPY #$0040 : BCC .lp
    BRA .no
.s6:                   ; op $06 id: continue in script id (at most 2 hops)
    LDA.l !T+$0C : INC : STA.l !T+$0C : CMP #$03 : BCS .no
    INY : LDA [$28],y
    REP #$20 : AND #$00FF : ASL : TAX : LDA.l $7FCE00,x : STA $28 : SEP #$20
    LDY #$0001 : BRA .lp
.no:
    CLC : BRA +
.yes:
    SEC
+   REP #$20
    PLA : STA $2A : PLA : STA $28
    PLX : PLY
    BCS .fire
    SEP #$20
    JML $C00D87        ; as "already matched": LDA #$01 : STA $A7 : LDA #$FF : PLP : RTS
.fire:
    SEP #$20
    LDA [$9F],y : CMP $0865 : BNE +
    JML $C00D87        ; the current script: nothing to do
+   REP #$20
    LDA.l !XP1X : STA $0815 : LDA.l !XP1Y : STA $0817
    LDA.l !XSV+4 : STA $0819 : LDA.l !XSV+6 : STA $081B
    LDA #$0001 : STA.l !XFIR
    LDA #$0000 : STA.l !P2SIG     ; P2 respawns next to P1 (also when the script goes on into a cutscene)
    SEP #$20
    LDA [$9F],y
    JML $C00D7E        ; STA $0406 : STA $0865 : JSR $0D90 (run it) ...

; STACK: the room-change code is stack-depth sensitive. A first version called C0:365A from bank FE with the saved
; values on the stack (36-38 bytes deeper than the 1P game ever runs a script exit): it worked, and 2 bytes more
; (a PHA around the call) crashed the game at the end of the fade-in (soak v122_exit_s11_05 seed 1000). So P2's
; probe is a plain JSR from C0 (coop_ev2), everything saved lives in RAM (!XSV), and coop_pre / coop_post leave by
; dropping their own JSL return address. A, X, Y are free here (each routine of the chain loads its own); P is kept.
; Co-op off: coop_pre reads !XPRB and the flag, then leaves: no RAM is written.
macro leave(target)    ; P on the stack, then our JSL return: drop the return, restore P, go to <target> in C0
    SEP #$20           ; (P waits in Y: no RAM write on the co-op-off path; C0:365A / 38EF overwrite Y anyway)
    REP #$10
    PLA : TAY
    PLA : PLA : PLA
    TYA : PHA
    PLP
    JML <target>
endmacro

coop_pre:              ; from the hero tick (coop_ev), before P1's event probe. D=0
    PHP
    REP #$30
    LDA.l !XPRB : CMP #$A55A : BNE +
    LDA #$0000 : STA.l !XPRB      ; P2's probe did not return: it took a hard exit (C0:450E). Respawn P2 next to P1.
    STA.l !P2SIG
    BRL .no
+   SEP #$20
    LDA.l !CO_FLAG+1 : CMP #$02 : BEQ + : BRL .no
+   REP #$20
    LDA.l !CO_FLAG : CMP #$02C0 : BEQ + : BRL .no
+   LDA.l !CO_SIG : CMP #$5AA5 : BEQ + : BRL .no
+   LDA.l !P2SIG : CMP #$A55A : BEQ + : BRL .no
+   LDA.l !DOWN : BEQ + : BRL .no
+   LDA.l !P2HID : BEQ + : BRL .no
+   LDA.l !XARM : BNE .armed
    LDA.l !P2X : SEC : SBC.l !XSX : BPL + : EOR #$FFFF : INC
+   CMP #$0010 : BCS .arm
    LDA.l !P2Y : SEC : SBC.l !XSY : BPL + : EOR #$FFFF : INC
+   CMP #$0010 : BCS .arm
    BRL .no
.arm:
    LDA #$0001 : STA.l !XARM
.armed:
    LDA.l $00421A : AND #$0F00 : BNE + : BRL .no    ; pad 2 d-pad held: P2 walks into it
+   LDA $0815 : STA.l !XSV+0 : STA.l !XP1X
    LDA $0817 : STA.l !XSV+2 : STA.l !XP1Y
    LDA $0819 : STA.l !XSV+4 : LDA $081B : STA.l !XSV+6
    LDA $0821 : STA.l !XSV+8 : LDA $0823 : STA.l !XSV+10
    LDA $00A7 : STA.l !XSV+12     ; $A7/$A8: script-row edge state of P1's probe
    LDA $0829 : STA.l !XSV+14
    LDA #$0000 : STA.l !XFIR : STA.l !XST2
    ; probe P2's candidate position (pos + step in the held direction), as P1's probe runs after its move and before
    ; the wall check (exit tiles are usually inside the wall line). An 8 px stepper (Ryo) probes the half step first:
    ; P2 spawns on P1's 4 px grid, so its 8 px grid can straddle a one-tile trigger or the map-edge clamp.
    LDA.l !SPD : BEQ + : CMP #$0009 : BCC ++
+   LDA #$0004
++  CMP #$0005 : BCC +
    STA.l !XST2
    LDA #$0004
+   STA.l !XSTP
    JSR coop_cand
    PLP
    RTL                ; -> coop_ev2
.no:
    %leave($C0365A)    ; P1's probe

coop_post:             ; P2's probe came back
    PHP
    REP #$30
    LDA #$0000 : STA.l !XPRB
    LDA.l !XSV+14 : STA $0829
    LDA.l !XSV+12 : STA $00A7
    LDA.l !XFIR : BNE .fired
    LDA.l !XST2 : BEQ .done
    STA.l !XSTP
    LDA #$0000 : STA.l !XST2
    JSR coop_cand
    %leave(coop_ev2)   ; second probe, full step
.done:
    LDA.l !XSV+0 : STA $0815 : LDA.l !XSV+2 : STA $0817
    LDA.l !XSV+4 : STA $0819 : LDA.l !XSV+6 : STA $081B
    LDA.l !XSV+8 : STA $0821 : LDA.l !XSV+10 : STA $0823
    %leave($C0365A)    ; P1's probe, as if nothing had happened
.fired:                ; an exit script ran and returned (op $10 moved P1): keep its position; P1's probe (old room)
    LDA $0815 : CLC : ADC #$0008 : STA $0821    ; is skipped this tick; probe point as C0:3307
    LDA $0817 : CLC : ADC #$0020 : STA $0823
    %leave($C0FF32)    ; RTS (end of chain): back to chain's JSR $3E5B / JSR $3320

coop_cand:             ; A16 X16, !XSTP = step: $0815/$0817 = P2 + step in the pad-2 direction (clamps as C0:3489-34BC),
                       ; probe point $0821/$0823 as C0:3307, !XPRB on
    LDA.l $00421A : XBA : AND #$000F : TAX
    LDA.l !P2X : STA $0815
    LDA.l p2_dxtab,x : AND #$00FF : BEQ .nx
    CMP #$0080 : BCC +
    LDA $0815 : SEC : SBC.l !XSTP : BMI .nx : BRA ++
+   LDA $0815 : CLC : ADC.l !XSTP : CMP $080D : BPL .nx
++  STA $0815
.nx:
    LDA.l !P2Y : STA $0817
    LDA.l p2_dytab,x : AND #$00FF : BEQ .ny
    CMP #$0080 : BCC +
    LDA $0817 : SEC : SBC.l !XSTP : BMI .ny : BRA ++
+   LDA $0817 : CLC : ADC.l !XSTP : CMP $080F : BPL .ny
++  STA $0817
.ny:
    LDA $0815 : CLC : ADC #$0008 : STA $0821
    LDA $0817 : CLC : ADC #$0020 : STA $0823
    LDA #$A55A : STA.l !XPRB
    RTS
assert pc() <= $FED600

; =============================================================================================
; coop-sep: P2 may scroll the camera until P1 is 8 px from the screen edge (p2_cam / p2_camlim), i.e. beyond P1's
; deadzone. P1's camera follow C0:3320 (3385 vertical: screen y < $30 up / >= $78 down; 33DB horizontal: x < $30
; left / >= $B0 right) scrolls every tick P1 is outside the deadzone, walking or not, which would pull the camera
; straight back. With co-op on and P2 spawned and up, the four scroll branches are taken only when P1 walks toward
; that edge this tick ($124B: 1 up, 2 up-right, 3 right ... 8 up-left) or P1 is within 8 px of the screen edge.
; Co-op off / P2 not there: the original code.
;   C0:3390 (down), C0:33B3 (up), C0:33E6 (right), C0:3409 (left): LDA $124B : STA $0836 -> JML : NOP : NOP
; =============================================================================================
org $C03390
    JML coop_cam_d : NOP #2
org $C033B3
    JML coop_cam_u : NOP #2
org $C033E6
    JML coop_cam_r : NOP #2
org $C03409
    JML coop_cam_l : NOP #2

macro camgate(mask, edge, cmp, go, skip)   ; A8 = P1's screen coordinate (kept for the skip path)
    PHA
    JSR coop_cam_on : BNE ?van
    LDA 1,s : CMP.b #<edge> : <cmp> ?van     ; at the screen margin: scroll as vanilla
    PHX
    REP #$20 : LDA $124B : AND #$000F : TAX : SEP #$20
    LDA.l <mask>,x
    PLX
    CMP #$00 : BNE ?van
    PLA
    JML <skip>
?van:
    PLA
    LDA $124B : STA $0836
    JML <go>
endmacro

; P1 outside the map's scroll band ($0811 <= pos < $0813 on the scroll axis; C0:3343 / C0:3370): vanilla never scrolls
; there because the camera is already at its end ($0811-$30 at the low end, $0813-$78 / $0813-$B0 at the high end).
; After a P2 push it may not be: then P1 walking toward that map end (or within 8 px of the screen edge) scrolls the
; camera with the game's own scroll code (same tick, same speed as P1) until it is back at the end value.
org $C03343            ; SEC : SBC $0067 (: SEP #$20 : STA $0807)
    JML coop_cam_obv
org $C03370            ; SEC : SBC $0069 (: SEP #$20 : STA $0806)
    JML coop_cam_obh

macro camscroll(body)  ; A8. run a C0:3385/33DB scroll branch (it ends PLP : RTS)
    PHK : PER ?r-1 : PEA !C0RTL
    PHP
    LDA $124B : STA $0836
    JML <body>
?r:
endmacro

macro camob(pos, cam, hi, hiedge, mlo, mhi, blo, bhi, cont, van)   ; A16 = P1 pos
    SEC : SBC <cam>
    PHA                              ; screen pos (16-bit)
    SEP #$20
    JSR coop_cam_on : BEQ + : BRL ?van
+   REP #$20
    LDA $0825 : AND #$00FF : STA.l !T+$0E
    LDA <pos> : CMP $0811 : BPL ?high
    LDA <cam> : SEC : SBC.l !T+$0E : BPL + : BRL ?van16              ; low end: camera after a step >= $0811-$30 ?
+   STA.l !T+$0E
    LDA $0811 : SEC : SBC #$0030 : CMP.l !T+$0E : BEQ + : BMI + : BRL ?van16
+   LDA 1,s : BMI ?lo : CMP #$0008 : BCC ?lo
    LDA $124B : AND #$000F : TAX : LDA.l <mlo>,x : AND #$00FF : BNE ?lo : BRL ?van16
?lo:
    PLA : SEP #$20
    %camscroll(<blo>)
    JML <cont>
?high:
    LDA <cam> : CLC : ADC.l !T+$0E : STA.l !T+$0E                    ; high end: camera after a step <= $0813-hi ?
    LDA $0813 : SEC : SBC.w #<hi> : CMP.l !T+$0E : BPL + : BRL ?van16
+   LDA 1,s : CMP.w #<hiedge> : BCS ?hi2
    LDA $124B : AND #$000F : TAX : LDA.l <mhi>,x : AND #$00FF : BNE ?hi2 : BRL ?van16
?hi2:
    PLA : SEP #$20
    %camscroll(<bhi>)
    JML <cont>
?van16:
    REP #$20
?van:
    REP #$20
    PLA
    JML <van>
endmacro

org $FED800
coop_cam_obv: %camob($0817, $0067, $0078, $00A9, coop_cm_u, coop_cm_d, $C033B9, $C03396, $C0334C, $C03347)
coop_cam_obh: %camob($0815, $0069, $00B0, $00D9, coop_cm_l, coop_cm_r, $C0340F, $C033EC, $C03379, $C03374)
coop_cam_d: %camgate(coop_cm_d, $A9, BCS, $C03396, $C033D4)
coop_cam_u: %camgate(coop_cm_u, $08, BCC, $C033B9, $C033D4)
coop_cam_r: %camgate(coop_cm_r, $D9, BCS, $C033EC, $C0342A)
coop_cam_l: %camgate(coop_cm_l, $08, BCC, $C0340F, $C0342A)
coop_cam_on:           ; A8. Z=1: co-op on, P2 spawned and up
    LDA.l !CO_FLAG+1 : CMP #$02 : BNE .r
    REP #$20
    LDA.l !CO_FLAG : CMP #$02C0 : BNE .r16
    LDA.l !P2SIG : CMP #$A55A : BNE .r16
    LDA.l !DOWN
.r16:
    SEP #$20               ; (SEP keeps Z)
.r: RTS
;            -  U  UR R  DR D  DL L  UL
coop_cm_u: db 0, 1, 1, 0, 0, 0, 0, 0, 1, 0,0,0,0,0,0,0
coop_cm_d: db 0, 0, 0, 0, 1, 1, 1, 0, 0, 0,0,0,0,0,0,0
coop_cm_r: db 0, 0, 1, 1, 1, 0, 0, 0, 0, 0,0,0,0,0,0,0
coop_cm_l: db 0, 0, 0, 0, 0, 0, 1, 1, 1, 0,0,0,0,0,0,0
assert pc() <= $FEE800

; =============================================================================================
; P2 stats in the game save. Each slot is $100 bytes at $30:6000/6100/6200:
;   +$00..1F signature (C0:12E4), +$20..7F = $0F80 progress, +$80..89 P1 stats.
; +$8A..8F is unused by the original and by v1.2.2: we store
;   $8A-8B "C2", $8C max life, $8D specials, $8E current life, $8F hero.
; Old / v1.2.2 saves have no "C2" signature: load uses P2 defaults (P1's max/specials).
; Saving without P2 ever initialised leaves those six bytes untouched.
; =============================================================================================
; Hook sites verified against v1.2.2 / unpatched DX:
;   C0:12CA  E8 C2 20 FA        INX : REP #$20 : PLX
;   C0:12CE  9B A2 E4 12        TXY : LDX #$12E4  (must stay; earlier hook overwrote this)
;   C0:1395  7A 82 81 FB        PLY : BRL $C00F1A  (epilogue is PLD : PLP : RTS)
; A first pass org'd one byte late (12CE / 1396) and JML'd $C00F1B (skips PLD) — load hung on a black fade.
org $C012CA
    JSL coop_save          ; was INX : REP #$20 : PLX (4 bytes)
org $C01395
    JML coop_load          ; was PLY : BRL $C00F1A (4 bytes). JML, not JSL: the original never returns here (BRL to PLD/PLP/RTS). A JSL would leave a 3-byte return on the stack and hang after coop_load's JML $C00F1A.

org $FEE000
coop_save:                 ; A8 X16, X = slot+$89 (last of the 10 P1 bytes just written)
    INX
    PHP
    REP #$20
    LDA.l !CO_SIG : CMP #$5AA5 : SEP #$20 : BNE .x
    LDA.b #$43 : STA.l $300000,x : INX     ; 'C'
    LDA.b #$32 : STA.l $300000,x : INX     ; '2'
    LDA.l !CO_P2+1 : STA.l $300000,x : INX
    LDA.l !CO_P2+2 : STA.l $300000,x : INX
    LDA.l !CO_P2   : STA.l $300000,x : INX
    LDA.l !CO_HERO : STA.l $300000,x
.x: PLP
    REP #$20               ; the displaced PLX pulls the caller's X from BELOW our 3-byte JSL return
    LDA 4,s : TAX          ; (a bare PLX here took the return address and the RTL jumped to junk: every
    LDA 2,s : STA 4,s      ;  in-game save crashed, co-op on or off). Move the return up 2 bytes, drop 2.
    LDA 1,s : STA 3,s      ; A is free: C0:12CE TXY / LDX #$12E4 / LDA #$001F
    PLA
    RTL

coop_load:                 ; A8 X16, X = slot+$89 (just loaded P1 $10BF)
    PHP
    INX
    LDA.l $300000,x : CMP.b #$43 : BNE .def
    INX
    LDA.l $300000,x : CMP.b #$32 : BNE .def
    INX
    LDA.l $300000,x : STA.l !CO_P2+1 : STA.l !CB_P2+1 : INX
    LDA.l $300000,x : STA.l !CO_P2+2 : STA.l !CB_P2+2 : INX
    LDA.l $300000,x : STA.l !CO_P2   : STA.l !CB_P2   : INX
    LDA.l $300000,x : STA.l !CO_HERO : STA.l !CB_HERO
    REP #$20 : LDA #$5AA5 : STA.l !CO_SIG : STA.l !CB_SIG : SEP #$20
    BRA .d
.def:
    LDA $10B7 : STA.l !CO_P2 : STA.l !CO_P2+1
    LDA $10B8 : STA.l !CO_P2+2
    LDA #$00 : STA.l !CO_HERO
.d: PLP
    PLY
    JML $C00F1A
assert pc() <= $FEE200
