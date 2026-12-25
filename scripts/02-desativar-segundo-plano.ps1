# Titulo: Desativar Apps em Segundo Plano e Widgets
# Desc: Impede que aplicativos da Store rodem em segundo plano e desativa Widgets e conteudos sugeridos para economizar RAM e CPU.

Write-Host '-- Desativando aplicativos em segundo plano e widgets' -ForegroundColor Magenta

# Bloquear execucao de apps UWP em segundo plano
Set-RegValue -Path 'HKCU\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' -Name 'GlobalUserDisabled' -Value 1 -Type REG_DWORD
Set-RegValue -Path 'HKCU\Software\Microsoft\Windows\CurrentVersion\Search' -Name 'BackgroundAppGlobalToggle' -Value 0 -Type REG_DWORD
Set-RegValue -Path 'HKLM\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy' -Name 'LetAppsRunInBackground' -Value 2 -Type REG_DWORD

# Desativar Widgets e Noticias/Interesses na barra de tarefas
Set-RegValue -Path 'HKLM\SOFTWARE\Policies\Microsoft\Dsh' -Name 'AllowNewsAndInterests' -Value 0 -Type REG_DWORD
Set-RegValue -Path 'HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'TaskbarDa' -Value 0 -Type REG_DWORD

# Desativar sugestoes e aplicativos instalados automaticamente no Menu Iniciar
Set-RegValue -Path 'HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SystemPaneSuggestionsEnabled' -Value 0 -Type REG_DWORD
Set-RegValue -Path 'HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SilentInstalledAppsEnabled' -Value 0 -Type REG_DWORD

Write-Host 'Apps em segundo plano e widgets desativados com sucesso.' -ForegroundColor Green
