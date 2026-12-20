Attribute VB_Name = "modCardio"
' CardioSys - Access: the app's logic, in one standard module. The forms call these functions
' from their event properties (OnClick ="=SearchClick()"), so there is no code behind forms.
' All data is synthetic. Test target, not medical software.
Option Compare Database
Option Explicit

Private Type SYSTEMTIME
    wYear As Integer
    wMonth As Integer
    wDayOfWeek As Integer
    wDay As Integer
    wHour As Integer
    wMinute As Integer
    wSecond As Integer
    wMilliseconds As Integer
End Type

Private Type OPENFILENAMEW
    lStructSize As Long
    hwndOwner As LongPtr
    hInstance As LongPtr
    lpstrFilter As LongPtr
    lpstrCustomFilter As LongPtr
    nMaxCustFilter As Long
    nFilterIndex As Long
    lpstrFile As LongPtr
    nMaxFile As Long
    lpstrFileTitle As LongPtr
    nMaxFileTitle As Long
    lpstrInitialDir As LongPtr
    lpstrTitle As LongPtr
    Flags As Long
    nFileOffset As Integer
    nFileExtension As Integer
    lpstrDefExt As LongPtr
    lCustData As LongPtr
    lpfnHook As LongPtr
    lpTemplateName As LongPtr
    pvReserved As LongPtr
    dwReserved As Long
    FlagsEx As Long
End Type

Private Declare PtrSafe Sub GetSystemTime Lib "kernel32" (ByRef st As SYSTEMTIME)
Private Declare PtrSafe Function GetSaveFileNameW Lib "comdlg32.dll" (ByRef ofn As OPENFILENAMEW) As Long
Private Declare PtrSafe Function CommDlgExtendedError Lib "comdlg32.dll" () As Long

Private Const OFN_OVERWRITEPROMPT As Long = &H2
Private Const OFN_HIDEREADONLY As Long = &H4
Private Const OFN_NOCHANGEDIR As Long = &H8
Private Const OFN_PATHMUSTEXIST As Long = &H800
Private Const OFN_EXPLORER As Long = &H80000

Private mChaos As Double
Private mFast As Boolean
Private mLog As String
Private mPending As String
Private mFound As Boolean
Private mPrevTab As Integer
Private mSplashStart As Single
Private mSplashTotal As Single

Private Function Dash() As String
    Dash = " " & ChrW(8212) & " "
End Function

' ---------------------------------------------------------------- start-up
' Options come on the command line: MSACCESS.EXE CardioSys.accdb /cmd chaos=0.2;seed=11;fast
' The Access Runtime shuts the application down on any unhandled VBA error, so every entry
' point traps it, logs where it happened and shows it in a CardioSys message box.
Private Sub VbaFail(ByVal where As String)
    Dim d As String
    d = Err.Number & " " & Err.Description
    On Error Resume Next
    LogEvent "vba_error", "where", where, "error", d
    Ask "Unexpected error in " & where & ": " & d, vbOKOnly + vbCritical
End Sub

Public Function Startup()
    On Error GoTo vba_fail
    Dim part As Variant, kv() As String, seeded As Boolean
    mChaos = 0.2
    For Each part In Split(Nz(Command(), ""), ";")
        kv = Split(Trim(CStr(part)) & "=", "=")
        Select Case LCase(kv(0))
            Case "chaos": mChaos = Val(kv(1))
            Case "seed": Rnd -1: Randomize Val(kv(1)): seeded = True
            Case "fast": mFast = True
        End Select
    Next
    If Not seeded Then Randomize
    OpenLog
    LogEvent "start", "chaos", Format(mChaos, "0.00"), "fast", IIf(mFast, "1", "0")
    DoCmd.ShowToolbar "Ribbon", acToolbarNo
    DoCmd.OpenForm "frmLogin"
    Exit Function
vba_fail:
    VbaFail "Startup"
End Function

' ---------------------------------------------------------------- event log
Private Sub OpenLog()
    Dim folder As String
    folder = Environ("TEMP") & "\cardiosys"
    If Len(Dir$(folder, vbDirectory)) = 0 Then MkDir folder
    mLog = folder & "\access-events.jsonl"
End Sub

Private Function JsonEsc(ByVal s As String) As String
    Dim i As Long, c As String, o As String
    For i = 1 To Len(s)
        c = Mid$(s, i, 1)
        Select Case AscW(c)
            Case 34, 92: o = o & "\" & c
            Case 0 To 31: o = o & "\u" & Right$("000" & Hex$(AscW(c)), 4)
            Case Else: o = o & c
        End Select
    Next
    JsonEsc = o
End Function

Private Function UtcStamp() As String
    Dim st As SYSTEMTIME
    GetSystemTime st
    UtcStamp = Format(st.wYear, "0000") & "-" & Format(st.wMonth, "00") & "-" & Format(st.wDay, "00") & "T" & _
        Format(st.wHour, "00") & ":" & Format(st.wMinute, "00") & ":" & Format(st.wSecond, "00") & "." & _
        Format(st.wMilliseconds, "000") & "Z"
End Function

Public Sub LogEvent(ByVal ev As String, ParamArray kv() As Variant)
    Dim line As String, i As Long, f As Integer
    If Len(mLog) = 0 Then OpenLog
    line = "{""ts"":""" & UtcStamp() & """,""app"":""access"",""event"":""" & ev & """"
    For i = LBound(kv) To UBound(kv) - 1 Step 2
        line = line & ",""" & kv(i) & """:""" & JsonEsc(CStr(kv(i + 1))) & """"
    Next
    line = line & "}"
    f = FreeFile
    Open mLog For Append As #f
    Print #f, line
    Close #f
End Sub

' ---------------------------------------------------------------- dialogs
Public Function Ask(ByVal text As String, ByVal buttons As VbMsgBoxStyle) As VbMsgBoxResult
    Dim r As VbMsgBoxResult, ans As String
    LogEvent "dialog", "text", text, "kind", "native"
    r = MsgBox(text, buttons, "CardioSys")
    Select Case r
        Case vbYes: ans = "Yes"
        Case vbNo: ans = "No"
        Case vbOK: ans = "OK"
        Case Else: ans = "Cancel"
    End Select
    LogEvent "dialog_answer", "text", text, "answer", ans
    Ask = r
End Function

Private Sub MaybeSessionWarning()
    If mChaos > 0 And Rnd() < mChaos Then Ask "Session will expire in 5 minutes.", vbOKOnly + vbInformation
End Sub

' ---------------------------------------------------------------- sign in and splash
Public Function LoginClick()
    On Error GoTo vba_fail
    Dim f As Form
    Set f = Forms!frmLogin
    If Nz(f!txtUser, "") = "cardio1" And Nz(f!txtPass, "") = "Test-1234" Then
        LogEvent "login_ok", "user", "cardio1"
        DoCmd.Close acForm, "frmLogin"
        DoCmd.OpenForm "frmLoading"
    Else
        LogEvent "login_fail", "user", Nz(f!txtUser, "")
        Ask "Invalid user ID or password.", vbOKOnly + vbCritical
    End If
    Exit Function
vba_fail:
    VbaFail "LoginClick"
End Function

Public Function LoadingStart()
    On Error GoTo vba_fail
    mSplashStart = Timer
    mSplashTotal = IIf(mFast, 0.3, 2 + Rnd() * 4)
    Forms!frmLoading!boxBar.Width = 0
    Forms!frmLoading.TimerInterval = 100
    Exit Function
vba_fail:
    VbaFail "LoadingStart"
End Function

Public Function LoadingTick()
    On Error GoTo vba_fail
    Dim f As Form, p As Single, steps As Variant
    Set f = Forms!frmLoading
    steps = Array("Connecting to procedure database", "Loading worklists", "Checking report signatures", "Starting")
    p = (Timer - mSplashStart) / mSplashTotal
    If p >= 1 Then
        f.TimerInterval = 0
        DoCmd.Close acForm, "frmLoading"
        DoCmd.OpenForm "frmHome"
        LogEvent "main_shown"
        Exit Function
    End If
    f!boxBar.Width = CLng(f!boxFrame.Width * p)
    f!lblStep.Caption = steps(Int(p * 4))
    Exit Function
vba_fail:
    VbaFail "LoadingTick"
End Function

' ---------------------------------------------------------------- home / search
Private Sub HomeStatus(ByVal s As String)
    Forms!frmHome!lblStatus.Caption = s
End Sub

Public Function SearchClick()
    On Error GoTo vba_fail
    Dim f As Form, q As String
    Set f = Forms!frmHome
    q = Trim(Nz(f!txtProc, ""))
    If Len(q) = 0 Then Exit Function
    LogEvent "search", "proc_no", q
    mPending = q
    mFound = False
    f!lstResults.RowSource = ""
    f!btnOpen.Enabled = False
    HomeStatus "Searching" & ChrW(8230)
    f.TimerInterval = IIf(mFast, 50, 300 + Int(Rnd() * 900))
    Exit Function
vba_fail:
    VbaFail "SearchClick"
End Function

Public Function HomeTimer()
    On Error GoTo vba_fail
    Dim f As Form, n As Long
    Set f = Forms!frmHome
    f.TimerInterval = 0
    n = DCount("*", "procedures", "proc_no='" & Replace(mPending, "'", "''") & "'")
    If n = 0 Then
        HomeStatus "No match."
        Ask "No procedure found for " & mPending & ".", vbOKOnly + vbExclamation
        f!txtProc.SetFocus
        Exit Function
    End If
    mFound = True
    ' A value list, not a query: Access refuses "Procedure no." as a column alias.
    Dim rs As DAO.Recordset, row As String, k As Variant
    Set rs = CurrentDb.OpenRecordset("SELECT * FROM procedures WHERE proc_no='" & Replace(mPending, "'", "''") & "'")
    row = ""
    For Each k In Array("proc_no", "mrn", "patient_name", "procedure", "proc_date", "cardiologist")
        row = row & ";" & Quoted(Nz(rs(k), ""))
    Next
    rs.Close
    ' LoadFromText leaves a list box's RowSourceType at Table/Query, so set it here.
    f!lstResults.RowSourceType = "Value List"
    f!lstResults.RowSource = """Procedure no."";""MRN"";""Patient"";""Procedure"";""Date"";""Cardiologist""" & row
    HomeStatus "1 procedure found."
    Exit Function
vba_fail:
    VbaFail "HomeTimer"
End Function

Private Function Quoted(v As String) As String
    Quoted = """" & Replace(v, """", """""") & """"
End Function

Public Function ResultsClick()
    On Error GoTo vba_fail
    Forms!frmHome!btnOpen.Enabled = mFound And Not IsNull(Forms!frmHome!lstResults)
    Exit Function
vba_fail:
    VbaFail "ResultsClick"
End Function

Public Function OpenClick()
    On Error GoTo vba_fail
    Dim proc As String
    If Not mFound Or IsNull(Forms!frmHome!lstResults) Then Exit Function
    proc = Nz(Forms!frmHome!lstResults.Column(0), "")   ' its Value comes back as the MRN column
    mPrevTab = 0
    Forms!frmHome.Visible = False
    DoCmd.OpenForm "frmRecord", WhereCondition:="proc_no='" & Replace(proc, "'", "''") & "'"
    Forms!frmRecord!lblBanner.Caption = proc & Dash() & Forms!frmRecord!patient_name & Dash() & "MRN " & Forms!frmRecord!mrn
    With Forms!frmRecord!lstDocs
        .RowSourceType = "Value List"
        .RowSource = """Document"";""Type"";""Status"";""Catheterisation report"";""PDF"";""" & _
            IIf(Forms!frmRecord!signed = "Y", "Signed", "Draft") & """;""Consent form"";""Scan"";""Filed"""
    End With
    LogEvent "open", "proc_no", proc
    Exit Function
vba_fail:
    VbaFail "OpenClick"
End Function

Public Function HomeClick()
    On Error GoTo vba_fail
    Dim proc As String
    If Not CurrentProject.AllForms("frmRecord").IsLoaded Then Exit Function
    proc = Nz(Forms!frmRecord!proc_no, "")
    LogEvent "home", "proc_no", proc
    DoCmd.Close acForm, "frmRecord"
    With Forms!frmHome
        .Visible = True
        !txtProc = Null
        !lstResults.RowSource = ""
        !btnOpen.Enabled = False
        !lblStatus.Caption = "Ready."
        !txtProc.SetFocus
    End With
    mFound = False
    Exit Function
vba_fail:
    VbaFail "HomeClick"
End Function

' ---------------------------------------------------------------- record
' The text boxes on the Procedure and Medications pages call these.
Public Function Shown(ByVal field As String, ByVal missing As Variant, ByVal normal As String) As String
    On Error GoTo vba_fail
    Shown = IIf(Nz(missing, "") = field, "(not recorded)", normal)
    Exit Function
vba_fail:
    Shown = "#Error " & Err.Number
End Function

Public Function MedItem(ByVal meds As Variant, ByVal i As Integer) As String
    On Error GoTo vba_fail
    Dim a() As String
    a = Split(Nz(meds, ""), ";")
    If i - 1 <= UBound(a) Then MedItem = a(i - 1)
    Exit Function
vba_fail:
    MedItem = "#Error " & Err.Number
End Function

Public Function MedLabel(ByVal meds As Variant, ByVal i As Integer) As String
    On Error GoTo vba_fail
    If Len(MedItem(meds, i)) > 0 Then MedLabel = "Medication " & i
    Exit Function
vba_fail:
    MedLabel = "#Error " & Err.Number
End Function

Public Function TabChange()
    On Error GoTo vba_fail
    Dim f As Form, t As Integer, names As Variant, missing As String
    Set f = Forms!frmRecord
    t = f!tabRec.Value
    names = Array("Summary", "Procedure", "Haemodynamics", "Medications", "Reports")
    missing = Nz(f!missing_field, "")
    If t = 4 And mPrevTab = 3 And Len(missing) > 0 Then
        If Ask("Record not filled: " & missing & " is missing. Continue anyway?", vbYesNo + vbExclamation) <> vbYes Then
            f!tabRec.Value = mPrevTab
            Exit Function
        End If
    End If
    MaybeSessionWarning
    mPrevTab = t
    LogEvent "tab", "proc_no", f!proc_no, "tab", names(t)
    Exit Function
vba_fail:
    VbaFail "TabChange"
End Function

' ---------------------------------------------------------------- export
Public Function ExportClick()
    On Error GoTo vba_fail
    Dim f As Form, proc As String, path As String
    If Not CurrentProject.AllForms("frmRecord").IsLoaded Then Exit Function
    Set f = Forms!frmRecord
    If f!tabRec.Value <> 4 Then Exit Function
    proc = f!proc_no
    If Nz(f!signed, "") <> "Y" Then
        If Ask("Unsigned report. Export a draft copy?", vbYesNo + vbQuestion) <> vbYes Then Exit Function
    End If
    MaybeSessionWarning
    path = SaveAsPath(proc & "_cath_report.pdf")
    If Len(path) = 0 Then
        LogEvent "save_cancel", "proc_no", proc
        Exit Function
    End If
    TempVars("proc") = proc
    On Error GoTo failed
    DoCmd.OutputTo acOutputReport, "rptCath", acFormatPDF, path, False
    On Error GoTo vba_fail
    LogEvent "saved", "proc_no", proc, "path", path, "bytes", CStr(FileLen(path))
    Exit Function
failed:
    Ask "Could not write " & path & ".", vbOKOnly + vbCritical
    Exit Function
vba_fail:
    VbaFail "ExportClick"
End Function

' The common Save As dialog (comdlg32), titled "Save report as". Returns "" when cancelled.
Private Function SaveAsPath(ByVal name As String) As String
    Dim ofn As OPENFILENAMEW, buf As String, fl As String, title As String, folder As String, ext As String
    buf = name & String$(1024 - Len(name), vbNullChar)
    fl = "PDF files (*.pdf)" & vbNullChar & "*.pdf" & vbNullChar & vbNullChar
    title = "Save report as"
    folder = Environ("USERPROFILE") & "\Documents"
    ext = "pdf"
    ofn.lStructSize = LenB(ofn)
    ofn.hwndOwner = Application.hWndAccessApp
    ofn.lpstrFilter = StrPtr(fl)
    ofn.nFilterIndex = 1
    ofn.lpstrFile = StrPtr(buf)
    ofn.nMaxFile = Len(buf)
    ofn.lpstrInitialDir = StrPtr(folder)
    ofn.lpstrTitle = StrPtr(title)
    ofn.lpstrDefExt = StrPtr(ext)
    ofn.Flags = OFN_EXPLORER Or OFN_OVERWRITEPROMPT Or OFN_PATHMUSTEXIST Or OFN_HIDEREADONLY Or OFN_NOCHANGEDIR
    If GetSaveFileNameW(ofn) <> 0 Then
        SaveAsPath = Left$(buf, InStr(buf, vbNullChar) - 1)
    ElseIf CommDlgExtendedError() <> 0 Then
        Ask "Save As failed (error " & CommDlgExtendedError() & ").", vbOKOnly + vbCritical
    End If
End Function

