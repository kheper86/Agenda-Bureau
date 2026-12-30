function Open-Settings {
    $p = Get-Palette
    $state = @{ Color = '#578BFF'; Index = -1 }
    $draft = [Collections.Generic.List[object]]::new()
    foreach ($entry in $script:feeds) {
        $draft.Add([pscustomobject]@{ Name = $entry.Name; Url = $entry.Url; Color = $entry.Color })
    }
    $dialog = [Windows.Window]::new()
    $dialog.Title = 'Paramètres — Agenda Bureau'
    $dialog.Width = 530
    $dialog.Height = 590
    $dialog.MinHeight = 440
    $dialog.Owner = $window
    $dialog.WindowStartupLocation = 'CenterOwner'
    $dialog.Background = Get-Brush $p.Background
    $dialog.Topmost = $window.Topmost
    $root = [Windows.Controls.DockPanel]::new()
    $root.Margin = [Windows.Thickness]::new(14)
    $bottom = [Windows.Controls.StackPanel]::new()
    $bottom.Margin = [Windows.Thickness]::new(0,8,0,0)
    $message = New-LabelText '' $p.Muted 12
    $bottom.Children.Add($message) | Out-Null
    $actions = [Windows.Controls.StackPanel]::new()
    $actions.Orientation = 'Horizontal'
    $actions.HorizontalAlignment = 'Right'
    $cancel = New-ActionButton 'Annuler'
    $cancel.Add_Click({ $dialog.Close() })
    $save = New-ActionButton 'Enregistrer'
    $actions.Children.Add($cancel) | Out-Null
    $actions.Children.Add($save) | Out-Null
    $bottom.Children.Add($actions) | Out-Null
    [Windows.Controls.DockPanel]::SetDock($bottom,'Bottom')
    $root.Children.Add($bottom) | Out-Null
    $tabs = [Windows.Controls.TabControl]::new()
    $tabs.Background = Get-Brush $p.Background
    $tabFeeds = [Windows.Controls.TabItem]::new()
    $tabFeeds.Header = 'Agendas'
    $tabApp = [Windows.Controls.TabItem]::new()
    $tabApp.Header = 'Application'
    $feedScroll = [Windows.Controls.ScrollViewer]::new()
    $feedScroll.VerticalScrollBarVisibility = 'Auto'
    $feedPanel = [Windows.Controls.StackPanel]::new()
    $feedPanel.Margin = [Windows.Thickness]::new(12)
    $feedScroll.Content = $feedPanel
    $tabFeeds.Content = $feedScroll
    $feedPanel.Children.Add((New-LabelText 'Agendas enregistrés' $p.Text 16)) | Out-Null
    $list = [Windows.Controls.ListBox]::new()
    $list.Height = 115
    $list.Margin = [Windows.Thickness]::new(0,6,0,8)
    $feedPanel.Children.Add($list) | Out-Null
    $name = [Windows.Controls.TextBox]::new()
    $name.Padding = [Windows.Thickness]::new(6)
    $feedPanel.Children.Add((New-LabelText 'Nom de l''agenda' $p.Muted 12)) | Out-Null
    $feedPanel.Children.Add($name) | Out-Null
    $feedPanel.Children.Add((New-LabelText 'Adresse secrète iCal de Google' $p.Muted 12)) | Out-Null
    $url = [Windows.Controls.PasswordBox]::new()
    $url.Padding = [Windows.Thickness]::new(6)
    $feedPanel.Children.Add($url) | Out-Null
    $feedPanel.Children.Add((New-LabelText 'Laisse le lien vide pour conserver celui d''un agenda existant.' $p.Muted 11)) | Out-Null
    $colorButton = New-ActionButton 'Choisir la couleur'
    $colorButton.HorizontalAlignment = 'Left'
    $colorButton.Margin = [Windows.Thickness]::new(0,8,0,4)
    $feedPanel.Children.Add($colorButton) | Out-Null
    $editActions = [Windows.Controls.StackPanel]::new()
    $editActions.Orientation = 'Horizontal'
    $add = New-ActionButton 'Ajouter'
    $new = New-ActionButton 'Nouveau'
    $remove = New-ActionButton 'Retirer'
    foreach ($button in @($add,$new,$remove)) { $editActions.Children.Add($button) | Out-Null }
    $feedPanel.Children.Add($editActions) | Out-Null
    function Update-FeedList {
        $list.Items.Clear()
        foreach ($entry in $draft) {
            $item = [Windows.Controls.ListBoxItem]::new()
            $row = [Windows.Controls.StackPanel]::new()
            $row.Orientation = 'Horizontal'
            $swatch = [Windows.Controls.Border]::new()
            try { $swatch.Background = Get-Brush $entry.Color } catch { $swatch.Background = Get-Brush '#578BFF' }
            $swatch.Width = 13
            $swatch.Height = 13
            $swatch.Margin = [Windows.Thickness]::new(2,2,8,2)
            $row.Children.Add($swatch) | Out-Null
            $row.Children.Add(([Windows.Controls.TextBlock]@{ Text = $entry.Name; VerticalAlignment = 'Center' })) | Out-Null
            $item.Content = $row
            $list.Items.Add($item) | Out-Null
        }
    }
    function Reset-Editor {
        $state.Index = -1
        $state.Color = '#578BFF'
        $list.SelectedIndex = -1
        $name.Clear()
        $url.Clear()
        $colorButton.Background = Get-Brush $state.Color
        $colorButton.Foreground = Get-Brush '#FFFFFF'
        $add.Content = 'Ajouter'
    }
    $list.Add_SelectionChanged({
        if ($list.SelectedIndex -ge 0 -and $list.SelectedIndex -lt $draft.Count) {
            $state.Index = $list.SelectedIndex
            $entry = $draft[$state.Index]
            $name.Text = $entry.Name
            $url.Clear()
            $state.Color = $entry.Color
            $colorButton.Background = Get-Brush $state.Color
            $colorButton.Foreground = Get-Brush '#FFFFFF'
            $add.Content = 'Modifier'
        }
    })
    $colorButton.Background = Get-Brush $state.Color
    $colorButton.Foreground = Get-Brush '#FFFFFF'
    $colorButton.Add_Click({
        $picker = [Windows.Forms.ColorDialog]::new()
        try {
            $picker.FullOpen = $true
            $picker.Color = [Drawing.ColorTranslator]::FromHtml($state.Color)
            if ($picker.ShowDialog() -eq [Windows.Forms.DialogResult]::OK) {
                $state.Color = '#{0:X2}{1:X2}{2:X2}' -f $picker.Color.R,$picker.Color.G,$picker.Color.B
                $colorButton.Background = Get-Brush $state.Color
            }
        } finally { $picker.Dispose() }
    })
    $add.Add_Click({
        $title = $name.Text.Trim()
        $address = $url.Password.Trim()
        if (-not $title) { $message.Text = 'Indique un nom pour cet agenda.'; return }
        if ($state.Index -ge 0 -and -not $address) { $address = $draft[$state.Index].Url }
        if (-not (Test-FeedAddress $address)) { $message.Text = 'Colle une adresse iCal HTTPS de Google Calendar.'; return }
        for ($i = 0; $i -lt $draft.Count; $i++) {
            if ($i -ne $state.Index -and $draft[$i].Url -eq $address) { $message.Text = 'Ce lien est déjà présent.'; return }
        }
        $entry = [pscustomobject]@{ Name = $title; Url = $address; Color = $state.Color }
        if ($state.Index -ge 0) { $draft[$state.Index] = $entry } else { $draft.Add($entry) }
        Update-FeedList
        Reset-Editor
        $message.Text = 'Agenda mis à jour. Pense à enregistrer.'
    })
    $new.Add_Click({ Reset-Editor })
    $remove.Add_Click({
        if ($state.Index -ge 0 -and $state.Index -lt $draft.Count) {
            $draft.RemoveAt($state.Index)
            Update-FeedList
            Reset-Editor
            $message.Text = 'Agenda retiré de la liste.'
        }
    })
    Update-FeedList
    Reset-Editor

    $appScroll = [Windows.Controls.ScrollViewer]::new()
    $appScroll.VerticalScrollBarVisibility = 'Auto'
    $appPanel = [Windows.Controls.StackPanel]::new()
    $appPanel.Margin = [Windows.Thickness]::new(12)
    $appScroll.Content = $appPanel
    $tabApp.Content = $appScroll
    $appPanel.Children.Add((New-LabelText 'Thème général' $p.Text 16)) | Out-Null
    $themeBox = [Windows.Controls.ComboBox]::new()
    $themeBox.Margin = [Windows.Thickness]::new(0,6,0,16)
    $themeBox.ItemsSource = @('Clair','Sombre','Nuit')
    $themeBox.SelectedItem = $script:theme
    $appPanel.Children.Add($themeBox) | Out-Null
    $appPanel.Children.Add((New-LabelText 'Mode de stockage' $p.Text 16)) | Out-Null
    $modeBox = [Windows.Controls.ComboBox]::new()
    $modeBox.Margin = [Windows.Thickness]::new(0,6,0,6)
    $modeBox.ItemsSource = @('Portable','Windows')
    $modeBox.SelectedItem = $script:storageMode
    $appPanel.Children.Add($modeBox) | Out-Null
    $modeHint = New-LabelText '' $p.Muted 12
    $appPanel.Children.Add($modeHint) | Out-Null
    $passwordPanel = [Windows.Controls.StackPanel]::new()
    $passwordPanel.Margin = [Windows.Thickness]::new(0,12,0,0)
    $passwordPanel.Children.Add((New-LabelText 'Mot de passe portable (8 caractères minimum)' $p.Muted 12)) | Out-Null
    $password = [Windows.Controls.PasswordBox]::new()
    $password.Padding = [Windows.Thickness]::new(6)
    $passwordPanel.Children.Add($password) | Out-Null
    $passwordPanel.Children.Add((New-LabelText 'Confirmer le mot de passe' $p.Muted 12)) | Out-Null
    $confirm = [Windows.Controls.PasswordBox]::new()
    $confirm.Padding = [Windows.Thickness]::new(6)
    $passwordPanel.Children.Add($confirm) | Out-Null
    $appPanel.Children.Add($passwordPanel) | Out-Null
    function Update-ModeHint {
        if ($modeBox.SelectedItem -eq 'Portable') {
            $modeHint.Text = if ($script:hasConfig -and $script:storageMode -eq 'Portable') {
                'Configuration dans le dossier de l''application. Laisse les mots de passe vides pour conserver le mot de passe actuel.'
            } else { 'Configuration dans le dossier de l''application. Choisis un mot de passe pour l''ouvrir sur tout PC Windows.' }
            $passwordPanel.Visibility = 'Visible'
        } else {
            $modeHint.Text = 'Configuration protégée par ton compte Windows, dans ton profil utilisateur.'
            $passwordPanel.Visibility = 'Collapsed'
        }
    }
    $modeBox.Add_SelectionChanged({ Update-ModeHint })
    Update-ModeHint
    $tabs.Items.Add($tabFeeds) | Out-Null
    $tabs.Items.Add($tabApp) | Out-Null
    $root.Children.Add($tabs) | Out-Null
    $dialog.Content = $root
    if ($SmokeTest) {
        $dialog.Opacity = 0
        $dialog.ShowInTaskbar = $false
        $dialog.Add_ContentRendered({
            try {
                $name.Text = 'Travail'
                $url.Password = 'https://calendar.google.com/calendar/ical/test/private-a/basic.ics'
                $add.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
                if ($draft.Count -ne 1) { throw 'Ajout impossible' }
                $list.SelectedIndex = 0
                $name.Text = 'Bureau'
                $add.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
                if ($draft[0].Name -ne 'Bureau') { throw 'Modification impossible' }
                $list.SelectedIndex = 0
                $remove.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
                if ($draft.Count -ne 0) { throw 'Retrait impossible' }
                $script:uiTestDone = $true
            } catch { $script:uiTestError = $_.ToString() }
            finally { $dialog.Close() }
        })
    }
    $save.Add_Click({
        if ($url.Password.Length -gt 0 -or $name.Text.Trim().Length -gt 0) {
            $tabs.SelectedItem = $tabFeeds
            $message.Text = 'Ajoute ou modifie l''agenda en cours avant d''enregistrer.'
            return
        }
        $mode = [string]$modeBox.SelectedItem
        $pass = ''
        if ($mode -eq 'Portable') {
            $pass = $password.Password
            if (-not $pass -and $script:hasConfig -and $script:storageMode -eq 'Portable' -and -not $confirm.Password) {
                $pass = $script:vaultPassword
            } elseif ($pass.Length -lt 8 -or $pass -cne $confirm.Password) {
                $tabs.SelectedItem = $tabApp
                $message.Text = 'Saisis deux fois le même mot de passe de 8 caractères minimum.'
                return
            }
        }
        try {
            $script:cleanupWarning = $false
            Write-ConfigFile $mode $pass ([string]$themeBox.SelectedItem) @($draft)
            $script:revision++
            $dialog.DialogResult = $true
        } catch {
            $message.Text = 'Enregistrement impossible. Vérifie les droits du dossier ou utilise le mode Portable.'
            $tabs.SelectedItem = $tabApp
        }
    })
    if ($dialog.ShowDialog()) {
        $script:shownItems = @()
        Apply-Theme
        $script:statusLabel.Text = if ($script:cleanupWarning) { 'Ancienne configuration à supprimer manuellement.' } else { 'Configuration enregistrée' }
        if ($script:pending.Count -gt 0) { $script:httpClient.CancelPendingRequests() }
        elseif ($script:feeds.Count -gt 0) { Start-Refresh }
        else { $script:nextRefresh = [DateTime]::MaxValue }
    }
}
