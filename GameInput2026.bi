#include Once "fbgfx.bi"
#If __FB_LANG__ = "fb"
    Using FB
#EndIf

Const MAX_SLOTS = 4
Const MAX_JOYSTICKS = 16
Const MAX_XINPUT = 4

' =========================================================
' WINDOWS-ONLY XINPUT DEFINITIONS
' =========================================================
#IfDef __FB_WIN32__
    Type XINPUT_GAMEPAD Field = 1
        wButtons As UShort
        bLeftTrigger As UByte
        bRightTrigger As UByte
        sThumbLX As Short
        sThumbLY As Short
        sThumbRX As Short
        sThumbRY As Short
    End Type

    Type XINPUT_STATE Field = 1
        dwPacketNumber As ULong
        Gamepad As XINPUT_GAMEPAD
    End Type

    Const XINPUT_GAMEPAD_DPAD_UP        = &H0001
    Const XINPUT_GAMEPAD_DPAD_DOWN      = &H0002
    Const XINPUT_GAMEPAD_DPAD_LEFT      = &H0004
    Const XINPUT_GAMEPAD_DPAD_RIGHT     = &H0008
    Const XINPUT_GAMEPAD_START          = &H0010
    Const XINPUT_GAMEPAD_BACK           = &H0020
    Const XINPUT_GAMEPAD_LEFT_THUMB     = &H0040
    Const XINPUT_GAMEPAD_RIGHT_THUMB    = &H0080
    Const XINPUT_GAMEPAD_LEFT_SHOULDER  = &H0100
    Const XINPUT_GAMEPAD_RIGHT_SHOULDER = &H0200
    Const XINPUT_GAMEPAD_A              = &H1000
    Const XINPUT_GAMEPAD_B              = &H2000
    Const XINPUT_GAMEPAD_X              = &H4000
    Const XINPUT_GAMEPAD_Y              = &H8000

    Type FnXInputGetState As Function StdCall (ByVal dwUserIndex As ULong, ByRef pState As XINPUT_STATE) As ULong
    
     'Force Windows WinMM to rescan newly plugged-in USB HID joysticks
    Declare Function joyConfigChanged Lib "winmm.dll" Alias "joyConfigChanged" (ByVal dwFlags As ULong) As ULong
#EndIf

' =========================================================
' SHARED CROSS-PLATFORM TYPES
' =========================================================
Enum GameAction
    ACT_UP = 0
    ACT_DOWN
    ACT_LEFT
    ACT_RIGHT
    ACT_FIRE
    ACT_JUMP
    ACT_COUNT
End Enum

Type InputSlot
    Prefix As String * 2
    JoyID As Integer
    Code As Integer
    DirVal As Integer
End Type

Type GameInputHandler
    Private:
        Bindings(ACT_COUNT - 1, MAX_SLOTS - 1) As InputSlot
        ActionNames(ACT_COUNT - 1) As String * 20
        
        MouseWheel As Integer
        MouseButtons As Integer
        
        #IfDef __FB_WIN32__
            XInputLib As Any Ptr
            pXInputGetState As FnXInputGetState
            XConnected(MAX_XINPUT - 1) As Boolean
            XButtons(MAX_XINPUT - 1) As UShort
            XAxis(MAX_XINPUT - 1, 5) As Single
            Declare Function MapXInputButtonBit(ByVal btnNum As Integer) As UShort
        #EndIf
        
        JoyConnected(MAX_JOYSTICKS - 1) As Boolean
        JoyButtons(MAX_JOYSTICKS - 1) As Integer
        PrevJoyButtons(MAX_JOYSTICKS - 1) As Integer
        JoyAxis(MAX_JOYSTICKS - 1, 7) As Single
        
        Declare Sub ParseToken(ByVal token As String, ByRef slot As InputSlot)
        Declare Sub ApplyStickDeadzone(ByRef x As Single, ByRef y As Single)
        Declare Function ApplyTriggerDeadzone(ByVal v As Single) As Single
        Declare Function IsTokenMapped(ByVal p As String, ByVal jid As Integer, ByVal code As Integer, ByVal dirVal As Integer) As Boolean
        
    Public:
        MouseX As Integer
        MouseY As Integer
        ConnectedXInputCount As Integer
        ConnectedJoyCount As Integer
        AxisDeadzone As Single
        AxisMax As Single
        LastTrigger As String
        WindowActive As Boolean
        QuitRequested As Boolean
        
        Declare Constructor()
        Declare Destructor()
        Declare Sub SetDeadzonePercent(ByVal centerPct As Single, ByVal outerPct As Single = 95.0)
        Declare Function GetDeadzonePercent() As Single
        Declare Sub DetectControllers()
        Declare Function IsXInputConnected(ByVal id As Integer) As Boolean
        Declare Function IsJoyConnected(ByVal id As Integer) As Boolean
        Declare Sub LoadControls(ByRef Filename As String)
        Declare Sub Update()
        Declare Function IsPressed(ByVal Act As GameAction) As Boolean
        Declare Function GetValue(ByVal Act As GameAction) As Single
        Declare Function GetActiveTriggers() As String
        Declare Function GetRawInputs(ByVal OnlyUnmapped As Boolean = False) As String
End Type

' --- Helpers ---
Function Fmt2(ByVal v As Single) As String
    Dim As Integer whole = Int(v)
    Dim As Integer frac0 = CInt((v - whole) * 100)
    If frac0 >= 100 Then whole += 1 : frac0 = 0
    Return whole & "." & Right("00" & frac0, 2)
End Function

Function FormatSlotToken(ByRef slot As InputSlot) As String
    Dim As String p = Trim(slot.Prefix)
    Select Case p
        Case "K", "M"
            Return p & slot.Code
        Case "X", "B"
            Return p & slot.JoyID & ":" & slot.Code
        Case "XA", "A"
            Dim As String signStr = IIf(slot.DirVal < 0, "-", "+")
            Return p & slot.JoyID & signStr & (slot.Code + 1)
    End Select
    Return ""
End Function

' --- Constructor & Destructor ---
Constructor GameInputHandler()
    This.WindowActive = True
    This.QuitRequested = False
    This.SetDeadzonePercent(22.0, 95.0)
    
    This.ActionNames(ACT_UP)    = "UP"
    This.ActionNames(ACT_DOWN)  = "DOWN"
    This.ActionNames(ACT_LEFT)  = "LEFT"
    This.ActionNames(ACT_RIGHT) = "RIGHT"
    This.ActionNames(ACT_FIRE)  = "FIRE"
    This.ActionNames(ACT_JUMP)  = "JUMP"
    
    #IfDef __FB_WIN32__
        This.XInputLib = DyLibLoad("xinput1_4.dll")
        If This.XInputLib = 0 Then This.XInputLib = DyLibLoad("xinput9_1_0.dll")
        If This.XInputLib <> 0 Then
            This.pXInputGetState = DyLibSymbol(This.XInputLib, "XInputGetState")
        End If
    #EndIf
    
    This.DetectControllers()
End Constructor

Destructor GameInputHandler()
    #IfDef __FB_WIN32__
        If This.XInputLib <> 0 Then DyLibFree(This.XInputLib)
    #EndIf
End Destructor

' --- Deadzone Methods ---
Sub GameInputHandler.SetDeadzonePercent(ByVal centerPct As Single, ByVal outerPct As Single = 95.0)
    If centerPct < 0.0 Then centerPct = 0.0
    If centerPct > 90.0 Then centerPct = 90.0
    If outerPct <= centerPct + 5.0 Then outerPct = centerPct + 5.0
    If outerPct > 100.0 Then outerPct = 100.0

    This.AxisDeadzone = centerPct / 100.0
    This.AxisMax = outerPct / 100.0
End Sub

Function GameInputHandler.GetDeadzonePercent() As Single
    Return This.AxisDeadzone * 100.0
End Function

Sub GameInputHandler.ApplyStickDeadzone(ByRef x As Single, ByRef y As Single)
    Dim As Single r = Sqr(x * x + y * y)
    If r <= This.AxisDeadzone Then
        x = 0.0
        y = 0.0
    Else
        Dim As Single clampedR = IIf(r > This.AxisMax, This.AxisMax, r)
        Dim As Single scale = ((clampedR - This.AxisDeadzone) / (This.AxisMax - This.AxisDeadzone)) / r
        x *= scale
        y *= scale
    End If
End Sub

Function GameInputHandler.ApplyTriggerDeadzone(ByVal v As Single) As Single
    Dim As Single absV = Abs(v)
    If absV <= This.AxisDeadzone Then Return 0.0
    If absV >= This.AxisMax Then Return Sgn(v) * 1.0
    Return Sgn(v) * ((absV - This.AxisDeadzone) / (This.AxisMax - This.AxisDeadzone))
End Function

#IfDef __FB_WIN32__
Function GameInputHandler.MapXInputButtonBit(ByVal btnNum As Integer) As UShort
    Select Case btnNum
        Case 1:  Return XINPUT_GAMEPAD_DPAD_UP
        Case 2:  Return XINPUT_GAMEPAD_DPAD_DOWN
        Case 3:  Return XINPUT_GAMEPAD_DPAD_LEFT
        Case 4:  Return XINPUT_GAMEPAD_DPAD_RIGHT
        Case 5:  Return XINPUT_GAMEPAD_START
        Case 6:  Return XINPUT_GAMEPAD_BACK
        Case 7:  Return XINPUT_GAMEPAD_LEFT_THUMB
        Case 8:  Return XINPUT_GAMEPAD_RIGHT_THUMB
        Case 9:  Return XINPUT_GAMEPAD_LEFT_SHOULDER
        Case 10: Return XINPUT_GAMEPAD_RIGHT_SHOULDER
        Case 11: Return XINPUT_GAMEPAD_A
        Case 12: Return XINPUT_GAMEPAD_B
        Case 13: Return XINPUT_GAMEPAD_X
        Case 14: Return XINPUT_GAMEPAD_Y
    End Select
    Return 0
End Function
#EndIf

' --- Controller Detection ---
Sub GameInputHandler.DetectControllers()
    #IfDef __FB_WIN32__
        ' Tell Windows WinMM to refresh its USB joystick device list!
        joyConfigChanged(0)
    #EndIf
    Dim As Integer i, dummyBtns
    Dim As Single a0, a1, a2, a3, a4, a5, a6, a7
    
    This.ConnectedXInputCount = 0
    #IfDef __FB_WIN32__
        Dim As XINPUT_STATE xState
        For i = 0 To MAX_XINPUT - 1
            If This.pXInputGetState <> 0 AndAlso This.pXInputGetState(i, xState) = 0 Then
                This.XConnected(i) = True
                This.ConnectedXInputCount += 1
            Else
                This.XConnected(i) = False
                This.XButtons(i) = 0
            End If
        Next i
    #EndIf
    
    This.ConnectedJoyCount = 0
    For i = 0 To MAX_JOYSTICKS - 1
        dummyBtns = 0
        If GetJoystick(i, dummyBtns, a0, a1, a2, a3, a4, a5, a6, a7) = 0 Then
            This.JoyConnected(i) = True
            This.ConnectedJoyCount += 1
        Else
            This.JoyConnected(i) = False
            This.JoyButtons(i) = 0
            This.PrevJoyButtons(i) = 0
        End If
    Next i
End Sub

Function GameInputHandler.IsXInputConnected(ByVal id As Integer) As Boolean
    #IfDef __FB_WIN32__
        If id >= 0 And id < MAX_XINPUT Then Return This.XConnected(id)
    #EndIf
    Return False
End Function

Function GameInputHandler.IsJoyConnected(ByVal id As Integer) As Boolean
    If id < 0 Or id >= MAX_JOYSTICKS Then Return False
    Return This.JoyConnected(id)
End Function

' --- Config Parsing ---
Sub GameInputHandler.ParseToken(ByVal token As String, ByRef slot As InputSlot)
    slot.Prefix = "  "
    slot.JoyID = 0
    slot.Code = 0
    slot.DirVal = 0

    token = UCase(Trim(token))
    If Len(token) < 2 Then Exit Sub
    
    If Left(token, 2) = "XA" Then
        Dim As String rest = Mid(token, 3)
        Dim As Integer signPos = InStr(rest, "-")
        If signPos = 0 Then signPos = InStr(rest, "+")
        Dim As Integer v = 0
        If signPos > 1 Then
            slot.JoyID = Val(Left(rest, signPos - 1))
            v = Val(Mid(rest, signPos))
        Else
            slot.JoyID = 0
            v = Val(rest)
        End If
        If Abs(v) >= 1 And Abs(v) <= 6 Then
            slot.Prefix = "XA"
            slot.DirVal = Sgn(v)
            slot.Code = Abs(v) - 1
        End If
        Exit Sub
    End If

    Dim As String p = Left(token, 1)
    Dim As String rest = Mid(token, 2)
    
    If p = "X" Or p = "B" Then
        Dim As Integer colonPos = InStr(rest, ":")
        If colonPos > 0 Then
            slot.JoyID = Val(Left(rest, colonPos - 1))
            slot.Code = Val(Mid(rest, colonPos + 1))
        Else
            slot.JoyID = 0
            slot.Code = Val(rest)
        End If
        If slot.Code >= 1 And slot.Code <= 16 Then slot.Prefix = p
        
    ElseIf p = "A" Then
        Dim As Integer signPos = InStr(rest, "-")
        If signPos = 0 Then signPos = InStr(rest, "+")
        Dim As Integer v = 0
        If signPos > 1 Then
            slot.JoyID = Val(Left(rest, signPos - 1))
            v = Val(Mid(rest, signPos))
        Else
            slot.JoyID = 0
            v = Val(rest)
        End If
        If Abs(v) >= 1 And Abs(v) <= 8 Then
            slot.Prefix = "A"
            slot.DirVal = Sgn(v)
            slot.Code = Abs(v) - 1
        End If
        
    ElseIf p = "K" Or p = "M" Then
        Dim As Integer numVal = Val(rest)
        If numVal >= 1 Then
            slot.Prefix = p
            slot.Code = numVal
        End If
    End If
End Sub

Sub GameInputHandler.LoadControls(ByRef Filename As String)
    Dim As Integer ff = FreeFile()
    If Open(Filename For Input As #ff) <> 0 Then
        Print "Error: Could not open " & Filename
        Exit Sub
    End If

    Dim As Integer a, s
    For a = 0 To ACT_COUNT - 1
        For s = 0 To MAX_SLOTS - 1
            This.Bindings(a, s).Prefix = "  "
            This.Bindings(a, s).JoyID = 0
            This.Bindings(a, s).Code = 0
            This.Bindings(a, s).DirVal = 0
        Next s
    Next a

    Dim As String lineStr, actionStr, valStr, token
    Dim As Integer eqPos, commaPos, i, slotIdx

    While Not EOF(ff)
        Line Input #ff, lineStr
        lineStr = Trim(lineStr)
        If lineStr = "" Or Left(lineStr, 1) = "'" Or Left(lineStr, 1) = "#" Then Continue While
        
        eqPos = InStr(lineStr, "=")
        If eqPos > 0 Then
            actionStr = UCase(Trim(Left(lineStr, eqPos - 1)))
            valStr = Trim(Mid(lineStr, eqPos + 1))
            
            If actionStr = "DEADZONE" Then
                This.SetDeadzonePercent(Val(valStr))
                Continue While
            End If
            
            For i = 0 To ACT_COUNT - 1
                If Trim(This.ActionNames(i)) = actionStr Then
                    slotIdx = 0
                    While valStr <> "" And slotIdx < MAX_SLOTS
                        commaPos = InStr(valStr, ",")
                        If commaPos > 0 Then
                            token = Left(valStr, commaPos - 1)
                            valStr = Mid(valStr, commaPos + 1)
                        Else
                            token = valStr
                            valStr = ""
                        End If
                        This.ParseToken(token, This.Bindings(i, slotIdx))
                        slotIdx += 1
                    Wend
                    Exit For
                End If
            Next i
        End If
    Wend
    Close #ff
End Sub

' --- Hardware Polling (Windows + Linux) ---
Sub GameInputHandler.Update()
    Dim As Event e
    While ScreenEvent(@e)
        Select Case e.type
            Case EVENT_WINDOW_GOT_FOCUS:  This.WindowActive = True
            Case EVENT_WINDOW_LOST_FOCUS: This.WindowActive = False
            Case EVENT_WINDOW_CLOSE:      This.QuitRequested = True
        End Select
    Wend

    Dim As Integer i, j
    If This.WindowActive = False Then
        This.MouseButtons = 0
        #IfDef __FB_WIN32__
            For i = 0 To MAX_XINPUT - 1
                This.XButtons(i) = 0
                For j = 0 To 5: This.XAxis(i, j) = 0.0: Next
            Next i
        #EndIf
        For i = 0 To MAX_JOYSTICKS - 1
            This.JoyButtons(i) = 0
            This.PrevJoyButtons(i) = 0
            For j = 0 To 7: This.JoyAxis(i, j) = 0.0: Next
        Next i
        Exit Sub
    End If

    Dim As Integer mx, my, mw, mb
    If GetMouse(mx, my, mw, mb) = 0 Then
        This.MouseX = mx
        This.MouseY = my
        This.MouseWheel = mw
        This.MouseButtons = mb
    Else
        This.MouseButtons = 0
    End If

    #IfDef __FB_WIN32__
        If This.pXInputGetState <> 0 Then
            Dim As XINPUT_STATE xState
            For i = 0 To MAX_XINPUT - 1
                If This.XConnected(i) = True Then
                    If This.pXInputGetState(i, xState) = 0 Then
                        This.XButtons(i) = xState.Gamepad.wButtons
                        This.XAxis(i, 0) = xState.Gamepad.sThumbLX / 32767.0
                        This.XAxis(i, 1) = -(xState.Gamepad.sThumbLY / 32767.0)
                        This.XAxis(i, 2) = xState.Gamepad.sThumbRX / 32767.0
                        This.XAxis(i, 3) = -(xState.Gamepad.sThumbRY / 32767.0)
                        This.XAxis(i, 4) = xState.Gamepad.bLeftTrigger / 255.0
                        This.XAxis(i, 5) = xState.Gamepad.bRightTrigger / 255.0

                        This.ApplyStickDeadzone(This.XAxis(i, 0), This.XAxis(i, 1))
                        This.ApplyStickDeadzone(This.XAxis(i, 2), This.XAxis(i, 3))
                        This.XAxis(i, 4) = This.ApplyTriggerDeadzone(This.XAxis(i, 4))
                        This.XAxis(i, 5) = This.ApplyTriggerDeadzone(This.XAxis(i, 5))
                    Else
                        This.XConnected(i) = False
                        This.XButtons(i) = 0
                        This.ConnectedXInputCount -= 1
                        For j = 0 To 5: This.XAxis(i, j) = 0.0: Next
                    End If
                End If
            Next i
        End If
    #EndIf

    Dim As Integer rawBtns
    For i = 0 To MAX_JOYSTICKS - 1
        If This.JoyConnected(i) = True Then
            rawBtns = 0
            If GetJoystick(i, rawBtns, _
                           This.JoyAxis(i, 0), This.JoyAxis(i, 1), This.JoyAxis(i, 2), This.JoyAxis(i, 3), _
                           This.JoyAxis(i, 4), This.JoyAxis(i, 5), This.JoyAxis(i, 6), This.JoyAxis(i, 7)) = 0 Then
                rawBtns = rawBtns And &H3FFF
                This.JoyButtons(i) = rawBtns And This.PrevJoyButtons(i)
                This.PrevJoyButtons(i) = rawBtns

                For j = 0 To 7
                    If This.JoyAxis(i, j) < -1.5 Or This.JoyAxis(i, j) > 1.5 Then
                        This.JoyAxis(i, j) = 0.0
                    End If
                Next j

                This.ApplyStickDeadzone(This.JoyAxis(i, 0), This.JoyAxis(i, 1))
                This.ApplyStickDeadzone(This.JoyAxis(i, 2), This.JoyAxis(i, 3))
                For j = 4 To 7
                    This.JoyAxis(i, j) = This.ApplyTriggerDeadzone(This.JoyAxis(i, j))
                Next j
            Else
                This.JoyConnected(i) = False
                This.JoyButtons(i) = 0
                This.PrevJoyButtons(i) = 0
                This.ConnectedJoyCount -= 1
                For j = 0 To 7: This.JoyAxis(i, j) = 0.0: Next
            End If
        End If
    Next i
End Sub

' --- Analog Strength Query (0.0 to 1.0) ---
Function GameInputHandler.GetValue(ByVal Act As GameAction) As Single
    Dim As Integer s, jid, code, dirVal
    Dim As String p
    Dim As Single maxVal = 0.0
    Dim As Single curVal = 0.0

    For s = 0 To MAX_SLOTS - 1
        p = Trim(This.Bindings(Act, s).Prefix)
        jid = This.Bindings(Act, s).JoyID
        code = This.Bindings(Act, s).Code
        dirVal = This.Bindings(Act, s).DirVal
        curVal = 0.0

        Select Case p
            Case "K"
                If code >= 1 And code <= 127 Then
                    If MultiKey(code) <> 0 Then curVal = 1.0
                End If
            Case "M"
                If code >= 1 And code <= 16 Then
                    If (This.MouseButtons And (1 Shl (code - 1))) <> 0 Then curVal = 1.0
                End If
            #IfDef __FB_WIN32__
                Case "X"
                    If jid >= 0 And jid < MAX_XINPUT Then
                        If This.XConnected(jid) = True Then
                            If (This.XButtons(jid) And This.MapXInputButtonBit(code)) <> 0 Then curVal = 1.0
                        End If
                    End If
                Case "XA"
                    If jid >= 0 And jid < MAX_XINPUT Then
                        If This.XConnected(jid) = True Then
                            If code >= 0 And code <= 5 And dirVal <> 0 Then
                                If dirVal < 0 And This.XAxis(jid, code) < 0.0 Then curVal = Abs(This.XAxis(jid, code))
                                If dirVal > 0 And This.XAxis(jid, code) > 0.0 Then curVal = This.XAxis(jid, code)
                            End If
                        End If
                    End If
            #EndIf
            Case "B"
                If jid >= 0 And jid < MAX_JOYSTICKS Then
                    If This.JoyConnected(jid) = True Then
                        If code >= 1 And code <= 16 Then
                            If (This.JoyButtons(jid) And (1 Shl (code - 1))) <> 0 Then curVal = 1.0
                        End If
                    End If
                End If
            Case "A"
                If jid >= 0 And jid < MAX_JOYSTICKS Then
                    If This.JoyConnected(jid) = True Then
                        If code >= 0 And code <= 7 And dirVal <> 0 Then
                            If dirVal < 0 And This.JoyAxis(jid, code) < 0.0 And This.JoyAxis(jid, code) >= -1.0 Then curVal = Abs(This.JoyAxis(jid, code))
                            If dirVal > 0 And This.JoyAxis(jid, code) > 0.0 And This.JoyAxis(jid, code) <= 1.0 Then curVal = This.JoyAxis(jid, code)
                        End If
                    End If
                End If
        End Select

        If curVal > maxVal Then
            maxVal = curVal
            This.LastTrigger = Trim(This.ActionNames(Act)) & " via " & FormatSlotToken(This.Bindings(Act, s))
        End If
    Next s

    If maxVal > 1.0 Then maxVal = 1.0
    Return maxVal
End Function

' --- Digital Action Query (True / False) ---
Function GameInputHandler.IsPressed(ByVal Act As GameAction) As Boolean
    Return (This.GetValue(Act) >= 0.5)
End Function

' --- Diagnostics ---
Function GameInputHandler.IsTokenMapped(ByVal p As String, ByVal jid As Integer, ByVal code As Integer, ByVal dirVal As Integer) As Boolean
    Dim As Integer a, s
    For a = 0 To ACT_COUNT - 1
        For s = 0 To MAX_SLOTS - 1
            If Trim(This.Bindings(a, s).Prefix) = p AndAlso _
               This.Bindings(a, s).JoyID = jid AndAlso _
               This.Bindings(a, s).Code = code AndAlso _
               This.Bindings(a, s).DirVal = dirVal Then
                Return True
            End If
        Next s
    Next a
    Return False
End Function

Function GameInputHandler.GetActiveTriggers() As String
    Dim As String report = ""
    Dim As Integer a, s, jid, code, dirVal
    Dim As String p
    Dim As Single v

    For a = 0 To ACT_COUNT - 1
        For s = 0 To MAX_SLOTS - 1
            p = Trim(This.Bindings(a, s).Prefix)
            jid = This.Bindings(a, s).JoyID
            code = This.Bindings(a, s).Code
            dirVal = This.Bindings(a, s).DirVal
            v = 0.0

            Select Case p
                Case "K"
                    If code >= 1 And code <= 127 Then
                        If MultiKey(code) <> 0 Then v = 1.0
                    End If
                Case "M"
                    If code >= 1 And code <= 16 Then
                        If (This.MouseButtons And (1 Shl (code - 1))) <> 0 Then v = 1.0
                    End If
                #IfDef __FB_WIN32__
                    Case "X"
                        If jid >= 0 And jid < MAX_XINPUT Then
                            If This.XConnected(jid) = True Then
                                If (This.XButtons(jid) And This.MapXInputButtonBit(code)) <> 0 Then v = 1.0
                            End If
                        End If
                    Case "XA"
                        If jid >= 0 And jid < MAX_XINPUT Then
                            If This.XConnected(jid) = True Then
                                If code >= 0 And code <= 5 Then
                                    If (dirVal < 0 And This.XAxis(jid, code) < 0.0) Or (dirVal > 0 And This.XAxis(jid, code) > 0.0) Then
                                        v = Abs(This.XAxis(jid, code))
                                    End If
                                End If
                            End If
                        End If
                #EndIf
                Case "B"
                    If jid >= 0 And jid < MAX_JOYSTICKS Then
                        If This.JoyConnected(jid) = True Then
                            If code >= 1 And code <= 16 Then
                                If (This.JoyButtons(jid) And (1 Shl (code - 1))) <> 0 Then v = 1.0
                            End If
                        End If
                    End If
                Case "A"
                    If jid >= 0 And jid < MAX_JOYSTICKS Then
                        If This.JoyConnected(jid) = True Then
                            If code >= 0 And code <= 7 Then
                                If (dirVal < 0 And This.JoyAxis(jid, code) < 0.0) Or (dirVal > 0 And This.JoyAxis(jid, code) > 0.0) Then
                                    v = Abs(This.JoyAxis(jid, code))
                                End If
                            End If
                        End If
                    End If
            End Select

            If v >= 0.5 Then
                report &= "[" & Trim(This.ActionNames(a)) & ":" & FormatSlotToken(This.Bindings(a, s)) & "(" & Fmt2(v) & ")] "
            End If
        Next s
    Next a

    If report = "" Then Return "None"
    Return report
End Function

Function GameInputHandler.GetRawInputs(ByVal OnlyUnmapped As Boolean = False) As String
    Dim As String rawList = ""
    Dim As Integer i, b, ax
    Dim As Single valMag

    For b = 1 To 127
        If MultiKey(b) <> 0 Then
            If Not OnlyUnmapped OrElse Not This.IsTokenMapped("K", 0, b, 0) Then rawList &= "K" & b & " "
        End If
    Next b

    For b = 1 To 8
        If (This.MouseButtons And (1 Shl (b - 1))) <> 0 Then
            If Not OnlyUnmapped OrElse Not This.IsTokenMapped("M", 0, b, 0) Then rawList &= "M" & b & " "
        End If
    Next b

    #IfDef __FB_WIN32__
        For i = 0 To MAX_XINPUT - 1
            If This.XConnected(i) = True Then
                For b = 1 To 14
                    If (This.XButtons(i) And This.MapXInputButtonBit(b)) <> 0 Then
                        If Not OnlyUnmapped OrElse Not This.IsTokenMapped("X", i, b, 0) Then rawList &= "X" & i & ":" & b & " "
                    End If
                Next b
                For ax = 0 To 5
                    valMag = This.XAxis(i, ax)
                    If valMag < 0.0 Then
                        If Not OnlyUnmapped OrElse Not This.IsTokenMapped("XA", i, ax, -1) Then rawList &= "XA" & i & "-" & (ax + 1) & "(" & Fmt2(Abs(valMag)) & ") "
                    ElseIf valMag > 0.0 Then
                        If Not OnlyUnmapped OrElse Not This.IsTokenMapped("XA", i, ax, 1) Then rawList &= "XA" & i & "+" & (ax + 1) & "(" & Fmt2(valMag) & ") "
                    End If
                Next ax
            End If
        Next i
    #EndIf

    For i = 0 To MAX_JOYSTICKS - 1
        If This.JoyConnected(i) = True Then
            For b = 1 To 16
                If (This.JoyButtons(i) And (1 Shl (b - 1))) <> 0 Then
                    If Not OnlyUnmapped OrElse Not This.IsTokenMapped("B", i, b, 0) Then rawList &= "B" & i & ":" & b & " "
                End If
            Next b
            For ax = 0 To 7
                valMag = This.JoyAxis(i, ax)
                If valMag < 0.0 And valMag >= -1.0 Then
                    If Not OnlyUnmapped OrElse Not This.IsTokenMapped("A", i, ax, -1) Then rawList &= "A" & i & "-" & (ax + 1) & "(" & Fmt2(Abs(valMag)) & ") "
                ElseIf valMag > 0.0 And valMag <= 1.0 Then
                    If Not OnlyUnmapped OrElse Not This.IsTokenMapped("A", i, ax, 1) Then rawList &= "A" & i & "+" & (ax + 1) & "(" & Fmt2(valMag) & ") "
                End If
            Next ax
        End If
    Next i

    If rawList = "" Then Return "None"
    Return rawList
End Function
