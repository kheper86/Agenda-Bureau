$script:portablePath = Join-Path $script:appDir 'agenda.vault'
$script:localDir = Join-Path $env:LOCALAPPDATA 'AgendaBureau'
$script:localPath = Join-Path $script:localDir 'agenda.dat'
$script:vaultPassword = ''
$script:storageMode = 'Portable'
$script:theme = 'Sombre'
$script:feeds = @()
$script:hasConfig = $false

function Write-ConfigFile([string]$mode, [string]$password, [string]$themeName, $entries) {
    $config = [ordered]@{ Version = 1; Theme = $themeName; Calendars = @($entries) }
    $json = ConvertTo-Json -InputObject $config -Depth 6 -Compress
    if ($mode -eq 'Portable') {
        if ($password.Length -lt 8) { throw 'Mot de passe trop court.' }
        $bytes = [AgendaVault]::Protect($json, $password)
        $path = $script:portablePath
    } else {
        $bytes = [Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::UTF8.GetBytes($json), $null, [Security.Cryptography.DataProtectionScope]::CurrentUser)
        $path = $script:localPath
        [IO.Directory]::CreateDirectory($script:localDir) | Out-Null
    }
    $temp = $path + '.' + [Guid]::NewGuid().ToString('N') + '.tmp'
    try {
        [IO.File]::WriteAllBytes($temp, $bytes)
        if ([IO.File]::Exists($path)) {
            try { [IO.File]::Replace($temp, $path, [NullString]::Value) }
            catch [IO.IOException] {
                # Certains supports amovibles ne permettent pas File.Replace.
                $backup = $path + '.' + [Guid]::NewGuid().ToString('N') + '.bak'
                [IO.File]::Move($path, $backup)
                try { [IO.File]::Move($temp, $path) }
                catch { if (-not [IO.File]::Exists($path)) { [IO.File]::Move($backup, $path) }; throw }
                try { [IO.File]::Delete($backup) } catch { $script:cleanupWarning = $true }
            }
        } else { [IO.File]::Move($temp, $path) }
    } finally { if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) } }
    $old = if ($mode -eq 'Portable') { $script:localPath } else { $script:portablePath }
    if ($script:hasConfig -and $script:storageMode -ne $mode -and [IO.File]::Exists($old)) {
        try { [IO.File]::Delete($old) } catch { $script:cleanupWarning = $true }
    }
    $script:storageMode = $mode
    $script:vaultPassword = if ($mode -eq 'Portable') { $password } else { '' }
    $script:theme = $themeName
    $script:feeds = @($entries)
    $script:hasConfig = $true
}

function Read-ConfigJson([string]$json) {
    $config = ConvertFrom-Json -InputObject $json
    if ($config.Version -ne 1) { throw 'Format de configuration inconnu.' }
    if ($config.Theme -in @('Clair','Sombre','Nuit')) { $script:theme = $config.Theme }
    $script:feeds = @($config.Calendars | Where-Object { $null -ne $_ -and (Test-FeedAddress $_.Url) })
    $script:hasConfig = $true
}

function Initialize-Config {
    if ([IO.File]::Exists($script:portablePath)) {
        $bytes = [IO.File]::ReadAllBytes($script:portablePath)
        while ($true) {
            $password = Request-Password 'Déverrouiller le mode portable'
            if ($null -eq $password) { return $false }
            try {
                $json = [AgendaVault]::Unprotect($bytes, $password)
                Read-ConfigJson $json
                $script:storageMode = 'Portable'
                $script:vaultPassword = $password
                return $true
            } catch {
                [Windows.MessageBox]::Show('Mot de passe incorrect ou fichier portable endommagé.', 'Agenda Bureau') | Out-Null
            }
        }
    }
    if ([IO.File]::Exists($script:localPath)) {
        try {
            $plain = [Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($script:localPath), $null, [Security.Cryptography.DataProtectionScope]::CurrentUser)
            Read-ConfigJson ([Text.Encoding]::UTF8.GetString($plain))
            $script:storageMode = 'Windows'
            return $true
        } catch {
            [Windows.MessageBox]::Show('Impossible de lire la configuration Windows de ce compte.', 'Agenda Bureau') | Out-Null
            return $false
        }
    }
    # Reprise des liens de la version précédente, si Windows permet de les lire.
    $legacy = Join-Path $env:LOCALAPPDATA 'WidgetCalendrier\calendar.dat'
    if ([IO.File]::Exists($legacy)) {
        try {
            $plain = [Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($legacy), $null, [Security.Cryptography.DataProtectionScope]::CurrentUser)
            $stored = [Text.Encoding]::UTF8.GetString($plain)
            $old = if ($stored.StartsWith('https://')) { @([pscustomobject]@{ Name = 'Agenda 1'; Url = $stored }) } else { @(ConvertFrom-Json $stored) }
            $script:feeds = @(foreach ($entry in $old) {
                if (Test-FeedAddress $entry.Url) { [pscustomobject]@{ Name = $entry.Name; Url = $entry.Url; Color = '#578BFF' } }
            })
        } catch {}
    }
    return $true
}
