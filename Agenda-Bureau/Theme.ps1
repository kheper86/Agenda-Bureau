$script:palettes = @{
    Clair = @{ Background='#F3F5FA'; Surface='#FFFFFF'; Text='#192338'; Muted='#53627B'; Accent='#315DD9'; Border='#D2D9E7' }
    Sombre = @{ Background='#182131'; Surface='#263248'; Text='#F3F6FF'; Muted='#B0BDD3'; Accent='#91ABFF'; Border='#39465C' }
    Nuit = @{ Background='#171127'; Surface='#29203D'; Text='#F7F1FF'; Muted='#C3B4D7'; Accent='#C2A4FF'; Border='#443459' }
}
$script:brushConverter = [Windows.Media.BrushConverter]::new()
function Get-Brush([string]$hex) { return $script:brushConverter.ConvertFromString($hex) }
function Get-Palette { return $script:palettes[$script:theme] }
function New-LabelText([string]$text, [string]$color, [double]$size = 13) {
    $label = [Windows.Controls.TextBlock]::new()
    $label.Text = $text
    $label.Foreground = Get-Brush $color
    $label.FontSize = $size
    $label.TextWrapping = 'Wrap'
    return $label
}
function New-ActionButton([string]$text) {
    $p = Get-Palette
    $button = [Windows.Controls.Button]::new()
    $button.Content = $text
    $button.Background = Get-Brush $p.Surface
    $button.Foreground = Get-Brush $p.Text
    $button.Padding = [Windows.Thickness]::new(9,5,9,5)
    $button.Margin = [Windows.Thickness]::new(2,2,2,2)
    return $button
}
function Request-Password([string]$title) {
    $p = Get-Palette
    $dialog = [Windows.Window]::new()
    $dialog.Title = 'Agenda Bureau'
    $dialog.Width = 380
    $dialog.SizeToContent = 'Height'
    $dialog.WindowStartupLocation = 'CenterScreen'
    $dialog.ResizeMode = 'NoResize'
    $dialog.Topmost = $true
    $dialog.Background = Get-Brush $p.Background
    $panel = [Windows.Controls.StackPanel]::new()
    $panel.Margin = [Windows.Thickness]::new(20)
    $panel.Children.Add((New-LabelText $title $p.Text 17)) | Out-Null
    $box = [Windows.Controls.PasswordBox]::new()
    $box.Margin = [Windows.Thickness]::new(0,12,0,8)
    $box.Padding = [Windows.Thickness]::new(7)
    $panel.Children.Add($box) | Out-Null
    $buttons = [Windows.Controls.StackPanel]::new()
    $buttons.Orientation = 'Horizontal'
    $buttons.HorizontalAlignment = 'Right'
    $cancel = New-ActionButton 'Annuler'
    $cancel.Add_Click({ $dialog.Close() })
    $ok = New-ActionButton 'Ouvrir'
    $ok.IsDefault = $true
    $ok.Add_Click({ if ($box.Password.Length -gt 0) { $dialog.DialogResult = $true } })
    $buttons.Children.Add($cancel) | Out-Null
    $buttons.Children.Add($ok) | Out-Null
    $panel.Children.Add($buttons) | Out-Null
    $dialog.Content = $panel
    $dialog.Add_ContentRendered({ $box.Focus() | Out-Null })
    if ($dialog.ShowDialog()) { return $box.Password }
    return $null
}
