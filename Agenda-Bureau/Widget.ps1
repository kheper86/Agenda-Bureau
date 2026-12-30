param([switch]$SmokeTest)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Net.Http, System.Security, System.Windows.Forms, System.Drawing
trap {
    if ($SmokeTest) { Write-Error $_ -ErrorAction Continue; exit 1 }
    [Windows.MessageBox]::Show("Démarrage impossible. Vérifie que le dossier de l’application est complet et accessible.", 'Agenda Bureau') | Out-Null
    break
}
$script:appDir = $PSScriptRoot
Add-Type -Path (Join-Path $PSScriptRoot 'Calendar.cs')
Add-Type -Path (Join-Path $PSScriptRoot 'Vault.cs')
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
function Test-FeedAddress([string]$address) {
    $uri = $null
    if (-not [Uri]::TryCreate($address, [UriKind]::Absolute, [ref]$uri)) { return $false }
    return ($uri.Scheme -eq 'https' -and $uri.IsDefaultPort -and
        ($uri.Host -eq 'calendar.google.com' -or $uri.Host -eq 'www.google.com') -and
        $uri.AbsolutePath.StartsWith('/calendar/ical/', [StringComparison]::OrdinalIgnoreCase) -and
        $uri.AbsolutePath.EndsWith('.ics', [StringComparison]::OrdinalIgnoreCase) -and
        [string]::IsNullOrEmpty($uri.UserInfo))
}
. (Join-Path $PSScriptRoot 'Storage.ps1')
. (Join-Path $PSScriptRoot 'Theme.ps1')
. (Join-Path $PSScriptRoot 'Settings.ps1')
if (-not $SmokeTest -and -not (Initialize-Config)) { exit }

$window = [Windows.Window]::new()
$window.Title = 'Agenda Bureau'
$window.Width = 385
$window.Height = 520
$window.WindowStyle = 'None'
$window.AllowsTransparency = $true
$window.ResizeMode = 'NoResize'
$window.Topmost = $true
$window.ShowInTaskbar = $true
$window.Background = [Windows.Media.Brushes]::Transparent
$script:frame = [Windows.Controls.Border]::new()
$script:frame.CornerRadius = [Windows.CornerRadius]::new(14)
$script:frame.BorderThickness = [Windows.Thickness]::new(1)
$grid = [Windows.Controls.Grid]::new()
$grid.Margin = [Windows.Thickness]::new(15)
foreach ($height in @('Auto','Auto','*','Auto')) {
    $row = [Windows.Controls.RowDefinition]::new()
    $row.Height = [Windows.GridLengthConverter]::new().ConvertFromString($height)
    $grid.RowDefinitions.Add($row)
}
$header = [Windows.Controls.Grid]::new()
$header.ColumnDefinitions.Add([Windows.Controls.ColumnDefinition]::new())
$col = [Windows.Controls.ColumnDefinition]::new()
$col.Width = [Windows.GridLength]::Auto
$header.ColumnDefinitions.Add($col)
$drag = [Windows.Controls.StackPanel]::new()
$drag.Background = [Windows.Media.Brushes]::Transparent
$script:caption = [Windows.Controls.TextBlock]::new()
$script:caption.Text = 'Agenda Bureau'
$script:caption.FontSize = 23
$script:caption.FontWeight = 'SemiBold'
$drag.Children.Add($script:caption) | Out-Null
$drag.Add_MouseLeftButtonDown({ if ($_.LeftButton -eq 'Pressed') { $window.DragMove() } })
$header.Children.Add($drag) | Out-Null
$actions = [Windows.Controls.StackPanel]::new()
$actions.Orientation = 'Horizontal'
$actions.VerticalAlignment = 'Center'
$script:pinButton = New-ActionButton '●'
$script:pinButton.ToolTip = 'Garder au premier plan'
$script:settingsButton = New-ActionButton '⚙'
$script:settingsButton.ToolTip = 'Paramètres'
$script:closeButton = New-ActionButton '×'
$script:closeButton.ToolTip = 'Fermer'
foreach ($button in @($script:pinButton,$script:settingsButton,$script:closeButton)) { $actions.Children.Add($button) | Out-Null }
[Windows.Controls.Grid]::SetColumn($actions,1)
$header.Children.Add($actions) | Out-Null
$grid.Children.Add($header) | Out-Null
$script:dateLabel = [Windows.Controls.TextBlock]::new()
$script:dateLabel.Margin = [Windows.Thickness]::new(0,9,0,10)
$script:dateLabel.FontSize = 13
[Windows.Controls.Grid]::SetRow($script:dateLabel,1)
$grid.Children.Add($script:dateLabel) | Out-Null
$scroll = [Windows.Controls.ScrollViewer]::new()
$scroll.VerticalScrollBarVisibility = 'Auto'
$script:eventPanel = [Windows.Controls.StackPanel]::new()
$scroll.Content = $script:eventPanel
[Windows.Controls.Grid]::SetRow($scroll,2)
$grid.Children.Add($scroll) | Out-Null
$footer = [Windows.Controls.DockPanel]::new()
$footer.Margin = [Windows.Thickness]::new(0,8,0,0)
$script:refreshButton = New-ActionButton 'Actualiser'
[Windows.Controls.DockPanel]::SetDock($script:refreshButton,'Right')
$footer.Children.Add($script:refreshButton) | Out-Null
$script:statusLabel = [Windows.Controls.TextBlock]::new()
$script:statusLabel.FontSize = 11
$script:statusLabel.TextWrapping = 'Wrap'
$script:statusLabel.VerticalAlignment = 'Center'
$footer.Children.Add($script:statusLabel) | Out-Null
[Windows.Controls.Grid]::SetRow($footer,3)
$grid.Children.Add($footer) | Out-Null
$script:frame.Child = $grid
$window.Content = $script:frame
$script:shownItems = @()
$script:pending = @()
$script:httpClient = $null
$script:revision = 0
$script:requestRevision = 0
$script:nextRefresh = [DateTime]::MaxValue

function Render-Events {
    $p = Get-Palette
    $script:eventPanel.Children.Clear()
    $last = [DateTime]::MinValue
    $culture = [Globalization.CultureInfo]::GetCultureInfo('fr-FR')
    foreach ($item in $script:shownItems) {
        $day = $item.Start.Date
        if ($day -ne $last) {
            $heading = if ($day -eq (Get-Date).Date) { "Aujourd’hui" } elseif ($day -eq (Get-Date).Date.AddDays(1)) { 'Demain' } else { $day.ToString('dddd d MMMM', $culture) }
            $label = New-LabelText $heading $p.Muted 13
            $label.Margin = [Windows.Thickness]::new(1,8,0,5)
            $script:eventPanel.Children.Add($label) | Out-Null
            $last = $day
        }
        $card = [Windows.Controls.Border]::new()
        $card.Background = Get-Brush $p.Surface
        $card.CornerRadius = [Windows.CornerRadius]::new(7)
        $card.Margin = [Windows.Thickness]::new(0,0,3,7)
        $card.Padding = [Windows.Thickness]::new(9)
        $row = [Windows.Controls.StackPanel]::new()
        $row.Orientation = 'Horizontal'
        $bar = [Windows.Controls.Border]::new()
        try { $bar.Background = Get-Brush $item.CalendarColor } catch { $bar.Background = Get-Brush '#578BFF' }
        $bar.Width = 4
        $bar.CornerRadius = [Windows.CornerRadius]::new(2)
        $bar.Margin = [Windows.Thickness]::new(0,0,9,0)
        $row.Children.Add($bar) | Out-Null
        $details = [Windows.Controls.StackPanel]::new()
        $details.MaxWidth = 295
        $time = if ($item.AllDay) { 'Toute la journée' } elseif ($item.End -gt $item.Start -and $item.End.Date -eq $item.Start.Date) { $item.Start.ToString('HH:mm') + ' – ' + $item.End.ToString('HH:mm') } else { $item.Start.ToString('HH:mm') }
        $details.Children.Add((New-LabelText ($time + ' · ' + $item.CalendarName) $p.Muted 11)) | Out-Null
        $details.Children.Add((New-LabelText $item.Title $p.Text 15)) | Out-Null
        $row.Children.Add($details) | Out-Null
        $card.Child = $row
        $script:eventPanel.Children.Add($card) | Out-Null
    }
    if ($script:shownItems.Count -eq 0) {
        $message = if ($script:feeds.Count -eq 0) { 'Ouvre les paramètres pour ajouter tes agendas Google.' } else { 'Aucun événement à afficher pour les 30 prochains jours.' }
        $script:eventPanel.Children.Add((New-LabelText $message $p.Muted 14)) | Out-Null
    }
}
function Apply-Theme {
    $p = Get-Palette
    $script:frame.Background = Get-Brush $p.Background
    $script:frame.BorderBrush = Get-Brush $p.Border
    $script:caption.Foreground = Get-Brush $p.Text
    $script:dateLabel.Foreground = Get-Brush $p.Muted
    $script:statusLabel.Foreground = Get-Brush $p.Muted
    foreach ($button in @($script:pinButton,$script:settingsButton,$script:closeButton,$script:refreshButton)) {
        $button.Background = Get-Brush $p.Surface
        $button.Foreground = Get-Brush $p.Text
    }
    $script:dateLabel.Text = (Get-Date).ToString('dddd d MMMM yyyy', [Globalization.CultureInfo]::GetCultureInfo('fr-FR'))
    Render-Events
}
function Start-Refresh {
    if ($script:feeds.Count -eq 0 -or $script:pending.Count -gt 0) { return }
    $script:statusLabel.Text = 'Synchronisation…'
    $script:refreshButton.IsEnabled = $false
    try {
        $handler = [Net.Http.HttpClientHandler]::new()
        $handler.AllowAutoRedirect = $false
        $script:httpClient = [Net.Http.HttpClient]::new($handler)
        $script:httpClient.Timeout = [TimeSpan]::FromSeconds(45)
        $script:requestRevision = $script:revision
        $script:pending = @(foreach ($entry in $script:feeds) {
            if (Test-FeedAddress $entry.Url) {
                [pscustomobject]@{ Entry = $entry; Task = $script:httpClient.GetStringAsync($entry.Url) }
            }
        })
        if ($script:pending.Count -eq 0) { throw 'Aucun lien valide' }
    } catch {
        if ($script:httpClient) { $script:httpClient.Dispose(); $script:httpClient = $null }
        $script:pending = @()
        $script:statusLabel.Text = 'Connexion impossible.'
        $script:refreshButton.IsEnabled = $true
    }
}
$timer = [Windows.Threading.DispatcherTimer]::new()
$timer.Interval = [TimeSpan]::FromMilliseconds(300)
$timer.Add_Tick({
    if ($script:pending.Count -gt 0) {
        $unfinished = @($script:pending | Where-Object { -not $_.Task.IsCompleted })
        if ($unfinished.Count -eq 0) {
            try {
                if ($script:requestRevision -eq $script:revision) {
                    $items = [Collections.Generic.List[CalendarItem]]::new()
                    $failed = 0
                    foreach ($request in $script:pending) {
                        try {
                            $raw = $request.Task.GetAwaiter().GetResult()
                            foreach ($item in [CalendarReader]::Read($raw, [DateTime]::Now, 30)) {
                                $item.CalendarName = $request.Entry.Name
                                $item.CalendarColor = $request.Entry.Color
                                $items.Add($item)
                            }
                        } catch { $failed++ }
                    }
                    $script:shownItems = @($items | Sort-Object Start, Title)
                    Render-Events
                    $script:statusLabel.Text = if ($failed -gt 0) { 'Échec pour ' + $failed + ' agenda(s).' } else { 'Mis à jour à ' + (Get-Date).ToString('HH:mm') }
                }
            } catch { $script:statusLabel.Text = 'Synchronisation impossible.' }
            finally {
                $script:pending = @()
                if ($script:httpClient) { $script:httpClient.Dispose(); $script:httpClient = $null }
                $script:refreshButton.IsEnabled = $true
                $script:nextRefresh = if ($script:requestRevision -ne $script:revision) { [DateTime]::Now } else { [DateTime]::Now.AddMinutes(5) }
            }
        }
    }
    if ([DateTime]::Now -ge $script:nextRefresh -and $script:pending.Count -eq 0) {
        $script:nextRefresh = [DateTime]::Now.AddMinutes(5)
        Start-Refresh
    }
})
$script:settingsButton.Add_Click({ Open-Settings })
$script:refreshButton.Add_Click({ Start-Refresh })
$script:closeButton.Add_Click({ $window.Close() })
$script:pinButton.Add_Click({
    $window.Topmost = -not $window.Topmost
    $script:pinButton.Content = if ($window.Topmost) { '●' } else { '○' }
})
$window.Add_SourceInitialized({
    $area = [Windows.SystemParameters]::WorkArea
    $window.Left = [Math]::Max($area.Left, $area.Right - $window.Width - 18)
    $window.Top = [Math]::Max($area.Top, $area.Bottom - $window.Height - 18)
})
$window.Add_ContentRendered({
    if ($SmokeTest) { return }
    Apply-Theme
    $timer.Start()
    if ($script:feeds.Count -gt 0) { Start-Refresh }
    else { $script:statusLabel.Text = 'Configuration nécessaire'; Open-Settings }
})
$window.Add_Closed({
    $timer.Stop()
    if ($script:httpClient) { $script:httpClient.Dispose() }
})
if ($SmokeTest) {
    foreach ($themeName in @('Clair','Sombre','Nuit')) {
        $script:theme = $themeName
        Apply-Theme
    }
    $raw = "BEGIN:VCALENDAR`nBEGIN:VEVENT`nUID:1`nDTSTART:20270104T090000Z`nDTEND:20270104T100000Z`nRRULE:FREQ=WEEKLY;COUNT=3`nSUMMARY:Réunion`nEND:VEVENT`nEND:VCALENDAR"
    $items = @([CalendarReader]::Read($raw,[DateTime]'2027-01-03T00:00:00',30))
    if ($items.Count -ne 3) { throw 'Récurrence incorrecte' }
    $items[0].CalendarName = 'Travail'
    $items[0].CalendarColor = '#FF3366'
    $script:shownItems = @($items[0])
    Render-Events
    if ($script:eventPanel.Children.Count -lt 2) { throw 'Affichage incorrect' }
    $sealed = [AgendaVault]::Protect('configuration test','motdepasse-test')
    if ([AgendaVault]::Unprotect($sealed,'motdepasse-test') -ne 'configuration test') { throw 'Coffre incorrect' }
    $wrong = $false
    try { [AgendaVault]::Unprotect($sealed,'incorrect') | Out-Null } catch { $wrong = $true }
    if (-not $wrong) { throw 'Mot de passe incorrect accepté' }
    $script:portablePath = Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString() + '.vault')
    try {
        $testEntries = @([pscustomobject]@{ Name = 'Travail'; Url = 'https://calendar.google.com/calendar/ical/test/private-a/basic.ics'; Color = '#FF3366' })
        Write-ConfigFile 'Portable' 'motdepasse-test' 'Clair' $testEntries
        Write-ConfigFile 'Portable' 'motdepasse-test' 'Nuit' $testEntries
        $saved = ConvertFrom-Json ([AgendaVault]::Unprotect([IO.File]::ReadAllBytes($script:portablePath),'motdepasse-test'))
        if ($saved.Theme -ne 'Nuit' -or $saved.Calendars[0].Color -ne '#FF3366') { throw 'Sauvegarde incorrecte' }
    } finally { if ([IO.File]::Exists($script:portablePath)) { [IO.File]::Delete($script:portablePath) } }
    $window.Opacity = 0
    $window.ShowInTaskbar = $false
    $window.Show()
    try {
        Open-Settings
        if ($script:uiTestError) { throw $script:uiTestError }
        if (-not $script:uiTestDone) { throw 'Paramètres non testés' }
    } finally { $window.Close() }
    Write-Output 'Tests réussis.'
    exit 0
}
$window.ShowDialog() | Out-Null
