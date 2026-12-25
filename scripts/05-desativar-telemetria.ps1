# Titulo: Desativar Telemetria e Rastreamento
# Desc: Desativa coleta de telemetria, servico DiagTrack, ID de publicidade, historico de atividades e feedback do Windows.

Write-Host '-- Desativando telemetria e rastreamento do Windows' -ForegroundColor Magenta

# Desativar politicas de telemetria e diagnostico
Set-RegValue -Path 'HKLM\SOFTWARE\Policies\Microsoft\Windows\DataCollection' -Name 'AllowTelemetry' -Value 0 -Type REG_DWORD
Set-RegValue -Path 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection' -Name 'AllowTelemetry' -Value 0 -Type REG_DWORD
Set-RegValue -Path 'HKLM\SOFTWARE\Policies\Microsoft\Windows\DataCollection' -Name 'DoNotShowFeedbackNotifications' -Value 1 -Type REG_DWORD

# Desativar ID de publicidade, historico de atividades e rastreamento de apps
Set-RegValue -Path 'HKCU\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' -Name 'Enabled' -Value 0 -Type REG_DWORD
Set-RegValue -Path 'HKLM\SOFTWARE\Policies\Microsoft\Windows\System' -Name 'EnableActivityFeed' -Value 0 -Type REG_DWORD
Set-RegValue -Path 'HKLM\SOFTWARE\Policies\Microsoft\Windows\System' -Name 'PublishUserActivities' -Value 0 -Type REG_DWORD
Set-RegValue -Path 'HKLM\SOFTWARE\Policies\Microsoft\Windows\System' -Name 'UploadUserActivities' -Value 0 -Type REG_DWORD
Set-RegValue -Path 'HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'Start_TrackProgs' -Value 0 -Type REG_DWORD

# Desativar feedback e experiencia personalizada
Set-RegValue -Path 'HKCU\Software\Microsoft\Siuf\Rules' -Name 'NumberOfSIUFInPeriod' -Value 0 -Type REG_DWORD
Set-RegValue -Path 'HKCU\Software\Microsoft\Windows\CurrentVersion\Privacy' -Name 'TailoredExperiencesWithDiagnosticDataEnabled' -Value 0 -Type REG_DWORD

# Parar e desativar servicos de telemetria
Set-ServiceStartup -Name 'DiagTrack', 'dmwappushservice' -Type Disabled -Stop

Write-Host 'Telemetria e rastreamento desativados com sucesso.' -ForegroundColor Green