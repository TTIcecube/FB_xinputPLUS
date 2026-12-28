#include "GameInput2026.bi"
' ==========================================
' EXAMPLE USAGE WITH HOT-SWAP
' ==========================================
ScreenRes 640, 480, 32
WindowTitle "FreeBASIC Unified Input Demo (Keyboard + Mouse + XInput + Legacy)"
Dim As GameInputHandler GameInput
GameInput.SetDeadzonePercent(10.0, 95.0)
GameInput.LoadControls("controls-xinput.cfg") ' 2. Load bindings from text file

' Player demo square coordinates
Dim As Single playerX = 320, playerY = 240
Dim As Single speed = 4.0

Do
    ScreenLock
    Cls

    ' Poll all hardware once per frame
    GameInput.Update()
    Locate 16, 2: Print "GetActiveTriggers(): "; GameInput.GetActiveTriggers()
    Locate 17, 2: Print "Raw Inputs (All)      : " & GameInput.GetRawInputs(False) ' Shows ALL raw inputs currently pressed (even unmapped buttons/sticks!)
    Locate 18, 2: Print "Raw Inputs (Unmapped) : " & GameInput.GetRawInputs(True) ' Or pass True to ONLY show buttons/keys that are NOT in controls.cfg yet:

    If Not GameInput.WindowActive Then
        GameInput.DetectControllers()
        Locate 30, 30: print "PAUSED"  ' Optional: Draw "PAUSED" overlay while alt-tabbed
        Sleep 50, 1
        'Continue Do
    End If
    
    ' Move player using unified actions
    Dim As Single moveX = GameInput.GetValue(ACT_RIGHT) - GameInput.GetValue(ACT_LEFT)
    Dim As Single moveY = GameInput.GetValue(ACT_DOWN)  - GameInput.GetValue(ACT_UP)

    'Optional: normalize diagonal vector so moving diagonally isn't 1.41x faster than straight
    Dim As Single mag = Sqr(moveX * moveX + moveY * moveY)
    If mag > 1.0 Then
        Locate 25, 2: print "Normalize diagonal vector"
        moveX /= mag
        moveY /= mag
    End If

    playerX += moveX * speed
    playerY += moveY * speed

    ' Draw HUD
    Locate 2, 2: Print "XInput Controllers: " & GameInput.ConnectedXInputCount & " | Legacy Joysticks: " & GameInput.ConnectedJoyCount
    Locate 3, 2: Print "Mouse X: " & GameInput.MouseX & "  Y: " & GameInput.MouseY
    Locate 4, 2: Print "Press Arrows to move around with square, only xinput up/down/left/right wil move it, Legacy is not configerd, only button 1 and 2"

    ' Draw Player Square (changes color when FIRE or JUMP is pressed)
    Dim As UInteger boxColor = RGB(0, 200, 255)
    If GameInput.IsPressed(ACT_FIRE) Then
        boxColor = RGB(255, 60, 60)
        Locate 6, 2: Print "ACTION: FIRE!"
    End If
    If GameInput.IsPressed(ACT_JUMP) Then
        boxColor = RGB(80, 255, 80)
        Locate 7, 2: Print "ACTION: JUMP!"
    End If

    Line (playerX - 15, playerY - 15)-(playerX + 15, playerY + 15), boxColor, BF

    ScreenUnlock
    Sleep 16, 1


' And at the bottom of your Do ... Loop:
Loop Until (MultiKey(SC_ESCAPE) <> 0) Or (GameInput.QuitRequested = True)
