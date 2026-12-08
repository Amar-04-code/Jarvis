param(
    [switch]$SelfTest,
    [string]$DataDirectory = (Join-Path $env:LOCALAPPDATA 'PersonalJarvis')
)

$ErrorActionPreference = 'Stop'
$planFile = Join-Path $DataDirectory 'plan.txt'
$apps = @{
    calculator = 'calc.exe'
    notepad = 'notepad.exe'
    settings = 'ms-settings:'
    explorer = 'explorer.exe'
}
$actions = @('help', 'time', 'date', 'read my plan', 'stop listening') +
    @($apps.Keys | Sort-Object | ForEach-Object { "open $_" })
$accent = '#58DDCD'
$muted = '#AEBED3'
$paper = '#EEF5FF'
$surface = '#172538'
$background = '#101A29'

function Add-Task([string]$Task) {
    $Task = $Task.Trim()
    if (!$Task -or $Task -match '[\r\n]') { throw 'Enter one task on a single line.' }
    [void](New-Item -ItemType Directory -Force -Path $DataDirectory)
    Add-Content -LiteralPath $planFile -Encoding UTF8 -Value ("{0} {1}" -f (Get-Date -Format 'yyyy-MM-dd'), $Task)
}

function Get-TodayTasks {
    $prefix = (Get-Date -Format 'yyyy-MM-dd') + ' '
    if (Test-Path -LiteralPath $planFile) {
        Get-Content -LiteralPath $planFile -Encoding UTF8 |
            Where-Object { $_.StartsWith($prefix) } |
            ForEach-Object { $_.Substring($prefix.Length).Trim() } |
            Where-Object { $_ }
    }
}

function Get-StartupShortcut {
    Join-Path ([Environment]::GetFolderPath('Startup')) 'Personal JARVIS.lnk'
}

function Set-Startup([bool]$Enable) {
    $path = Get-StartupShortcut
    if ($Enable) {
        $shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut($path)
        $shortcut.TargetPath = Join-Path $PSHOME 'powershell.exe'
        $shortcut.Arguments = '-NoProfile -ExecutionPolicy RemoteSigned -STA -WindowStyle Hidden -File "' + $PSCommandPath + '"'
        $shortcut.WorkingDirectory = $PSScriptRoot
        $shortcut.Description = 'Start Personal JARVIS after Windows sign-in'
        $shortcut.Save()
    } elseif (Test-Path -LiteralPath $path) {
        Remove-Item -LiteralPath $path
    }
}

Add-Type -AssemblyName System.Windows.Forms,System.Drawing,System.Speech
Add-Type -Path (Join-Path $PSScriptRoot 'Microphone.cs') -ReferencedAssemblies @(
    'System.dll', [System.Speech.Recognition.SpeechRecognitionEngine].Assembly.Location
)
[Windows.Forms.Application]::EnableVisualStyles()
$script:voice = $null
$script:microphone = $null

function Reply([string]$Message) {
    $response.Text = $Message
    if ($speakReplies.Checked -and !$SelfTest) {
        try {
            if (!$script:voice) { $script:voice = [System.Speech.Synthesis.SpeechSynthesizer]::new() }
            $script:voice.SpeakAsyncCancelAll()
            [void]$script:voice.SpeakAsync($Message)
        } catch {
            $speakReplies.Checked = $false
            $response.Text += [Environment]::NewLine + 'Speech playback is unavailable. Check your Windows sound output.'
        }
    }
}

function Update-Plan {
    $day.Text = Get-Date -Format 'dddd, dd MMMM'
    $tasks.Items.Clear()
    foreach ($task in @(Get-TodayTasks)) { [void]$tasks.Items.Add($task) }
    $emptyPlan.Visible = $tasks.Items.Count -eq 0
}

function Stop-Microphone {
    if ($script:microphone) { $script:microphone.Dispose() }
    $script:microphone = $null
    $listen.Text = 'Enable microphone'
    $status.Text = 'Native microphone off'
}

function Submit-Command([string]$InputText) {
    $command = ($InputText.Trim() -replace '^jarvis[\s,]+', '').Trim()
    if (!$command) { return }
    try {
        switch -Regex ($command) {
            '^help$' { Reply 'Try add buy groceries, read my plan, open calculator, time, or date.' }
            '^add\s+(.+)$' {
                Add-Task $Matches[1]
                Update-Plan
                Reply 'Added to today’s plan.'
            }
            '^read my plan$' {
                Update-Plan
                if (!$tasks.Items.Count) { Reply 'Your plan is empty today.'; break }
                Reply ("On your plan today: " + ($tasks.Items -join '. ') + '.')
            }
            '^stop listening$' { Stop-Microphone; Reply 'Microphone off.' }
            '^time$' { Reply ('It is ' + (Get-Date -Format 'h:mm tt') + '.') }
            '^date$' { Reply ('Today is ' + (Get-Date -Format 'dddd, MMMM d, yyyy') + '.') }
            '^open (calculator|notepad|settings|explorer)$' {
                $app = $Matches[1].ToLowerInvariant()
                Start-Process $apps[$app]
                Reply "Opening $app."
            }
            default { Reply 'I did not recognize that command. Try help.' }
        }
    } catch { Reply $_.Exception.Message }
}

function Color([string]$Hex) { [Drawing.ColorTranslator]::FromHtml($Hex) }

function New-Label([string]$Text, [int]$Size, [string]$Tint, [bool]$Bold = $false) {
    $label = New-Object Windows.Forms.Label
    $label.Text = $Text
    $label.AutoSize = $true
    $label.Margin = New-Object Windows.Forms.Padding(0, 0, 0, 8)
    $label.ForeColor = Color $Tint
    $style = if ($Bold) { [Drawing.FontStyle]::Bold } else { [Drawing.FontStyle]::Regular }
    $label.Font = New-Object Drawing.Font('Segoe UI', $Size, $style)
    return $label
}

function New-Button([string]$Text, [bool]$Primary = $false) {
    $button = New-Object Windows.Forms.Button
    $button.Text = $Text
    $button.AutoSize = $true
    $button.AutoSizeMode = 'GrowAndShrink'
    $button.MinimumSize = New-Object Drawing.Size(96, 38)
    $button.Margin = New-Object Windows.Forms.Padding(0, 0, 8, 8)
    $button.FlatStyle = 'Flat'
    $button.FlatAppearance.BorderColor = Color '#526982'
    $button.ForeColor = if ($Primary) { Color $background } else { Color $paper }
    $button.BackColor = if ($Primary) { Color $accent } else { Color $surface }
    return $button
}

function New-Row {
    $row = New-Object Windows.Forms.FlowLayoutPanel
    $row.Dock = 'Fill'
    $row.AutoSize = $true
    $row.WrapContents = $true
    return $row
}

$window = New-Object Windows.Forms.Form
$window.Text = 'Personal JARVIS'
$window.StartPosition = 'CenterScreen'
$window.ClientSize = New-Object Drawing.Size(800, 660)
$window.MinimumSize = New-Object Drawing.Size(640, 625)
$window.AutoScaleMode = 'Dpi'
$window.BackColor = Color $background
$window.ForeColor = Color $paper
$window.Font = New-Object Drawing.Font('Segoe UI', 11)

$layout = New-Object Windows.Forms.TableLayoutPanel
$layout.Dock = 'Fill'
$layout.Padding = New-Object Windows.Forms.Padding(30, 24, 30, 18)
$layout.ColumnCount = 1
$layout.RowCount = 12
$layout.AutoScroll = $true
for ($index = 0; $index -lt $layout.RowCount; $index++) {
    $size = if ($index -eq 4) { 'Percent' } else { 'AutoSize' }
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle($size, 100)))
}
$window.Controls.Add($layout)

$day = New-Label '' 11 $accent $true
$heading = New-Label 'What are we doing today?' 29 $paper $true
$planTitle = New-Label 'Today’s plan' 15 $paper $true
$emptyPlan = New-Label 'No tasks yet. Enter “add” followed by a task below.' 10 $muted
$tasks = New-Object Windows.Forms.ListBox
$tasks.AccessibleName = 'Tasks for today'
$tasks.Dock = 'Fill'
$tasks.IntegralHeight = $false
$tasks.MinimumSize = New-Object Drawing.Size(0, 75)
$tasks.BackColor = Color $surface
$tasks.ForeColor = Color $paper

$shortcuts = New-Row
$read = New-Button 'Read plan'
$calculator = New-Button 'Calculator'
$explorer = New-Button 'File Explorer'
$shortcuts.Controls.AddRange(@($read, $calculator, $explorer))

$commandLabel = New-Label 'Command' 12 $paper $true
$commandRow = New-Object Windows.Forms.TableLayoutPanel
$commandRow.Dock = 'Fill'
$commandRow.AutoSize = $true
$commandRow.ColumnCount = 2
[void]$commandRow.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 100)))
[void]$commandRow.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('AutoSize')))
$entry = New-Object Windows.Forms.TextBox
$entry.AccessibleName = 'JARVIS command'
$entry.Dock = 'Fill'
$entry.BackColor = Color $surface
$entry.ForeColor = Color $paper
$entry.Margin = New-Object Windows.Forms.Padding(0, 5, 12, 6)
$send = New-Button 'Run command' $true
$commandRow.Controls.Add($entry, 0, 0)
$commandRow.Controls.Add($send, 1, 0)
$window.AcceptButton = $send

$response = New-Object Windows.Forms.TextBox
$response.AccessibleName = 'JARVIS response'
$response.ReadOnly = $true
$response.Multiline = $true
$response.ScrollBars = 'Vertical'
$response.Dock = 'Fill'
$response.Height = 64
$response.BackColor = Color $surface
$response.ForeColor = Color $paper

$settings = New-Row
$listen = New-Button 'Enable microphone'
$settings.Controls.Add($listen)
$speakReplies = New-Object Windows.Forms.CheckBox
$speakReplies.Text = 'Speak replies'
$speakReplies.Checked = $true
$startup = New-Object Windows.Forms.CheckBox
$startup.Text = 'Start at sign-in'
$startup.Checked = Test-Path -LiteralPath (Get-StartupShortcut)
foreach ($toggle in @($speakReplies, $startup)) {
    $toggle.AutoSize = $true
    $toggle.Margin = New-Object Windows.Forms.Padding(8, 8, 8, 0)
    $settings.Controls.Add($toggle)
}
$status = New-Label 'Native microphone off' 10 $muted
$hint = New-Label 'Windows Voice Access can dictate into the command box.' 10 $muted
$elements = @($day, $heading, $planTitle, $emptyPlan, $tasks, $shortcuts,
    $commandLabel, $commandRow, $response, $settings, $status, $hint)
for ($index = 0; $index -lt $elements.Count; $index++) { $layout.Controls.Add($elements[$index], 0, $index) }

$send.Add_Click({
    $command = $entry.Text
    $entry.Clear()
    Submit-Command $command
    [void]$entry.Focus()
})
$read.Add_Click({ Submit-Command 'read my plan' })
$calculator.Add_Click({ Submit-Command 'open calculator' })
$explorer.Add_Click({ Submit-Command 'open explorer' })
$startup.Add_Click({
    try { Set-Startup $startup.Checked }
    catch {
        $startup.Checked = Test-Path -LiteralPath (Get-StartupShortcut)
        Reply ("Could not change sign-in startup. " + $_.Exception.Message)
    }
})
$listen.Add_Click({
    if ($script:microphone) { Stop-Microphone; return }
    try {
        $phrases = [string[]]@($actions | ForEach-Object { "Jarvis $_" })
        $script:microphone = New-Object PersonalJarvis.Microphone -ArgumentList (, $phrases)
        $listen.Text = 'Disable microphone'
        $status.Text = 'Listening for “Jarvis” followed by a command'
    } catch {
        $status.Text = 'Native microphone unavailable'
        Reply ($_.Exception.GetBaseException().Message + ' You can dictate into Command using Windows Voice Access.')
    }
})

$timer = New-Object Windows.Forms.Timer
$timer.Interval = 250
$timer.Add_Tick({
    if ($day.Text -ne (Get-Date -Format 'dddd, dd MMMM')) { Update-Plan }
    if (!$script:microphone) { return }
    if ($script:voice -and $script:voice.State -eq 'Speaking') {
        while ($script:microphone.TakeCommand()) {}
        return
    }
    $heard = $script:microphone.TakeCommand()
    if ($heard) { Submit-Command $heard }
})
$window.Add_Shown({
    Update-Plan
    [void]$entry.Focus()
    Reply 'Hello. What are we doing today?'
    $timer.Start()
})
$window.Add_FormClosed({
    $timer.Dispose()
    if ($script:microphone) { $script:microphone.Dispose() }
    if ($script:voice) { $script:voice.Dispose() }
})

if ($SelfTest) {
    # Exercise the same button and command handler used by the visible app.
    $window.Add_Shown({
        try {
            if ($heading.Text -ne 'What are we doing today?' -or $response.Text -notlike 'Hello*') {
                throw 'Missing greeting.'
            }
            $entry.Text = 'add Pick up groceries'
            $send.PerformClick()
            if ('Pick up groceries' -notin $tasks.Items) { throw "Task absent. $($response.Text)" }
            $tasks.Items.Clear()
            $read.PerformClick()
            if ($response.Text -notmatch 'Pick up groceries') { throw 'Task did not reload.' }
            Submit-Command 'Jarvis time'
            if ($response.Text -notlike 'It is *') { throw 'Time command failed.' }
        } catch { $script:testFailure = $_ }
        finally { $window.Close() }
    })
}

[Windows.Forms.Application]::Run($window)
if ($SelfTest) {
    if ($script:testFailure) { throw $script:testFailure }
    Write-Output 'UI smoke test passed.'
}
