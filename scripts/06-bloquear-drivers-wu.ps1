# Titulo: Bloquear Drivers no Windows Update
# Desc: Impede que o Windows Update baixe, instale ou substitua drivers automaticamente no sistema.

Write-Host '-- Bloqueando atualizacoes automaticas de drivers via Windows Update' -ForegroundColor Magenta

Set-RegValue -Path 'HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate' -Name 'ExcludeWUDriversInQualityUpdate' -Value 1 -Type REG_DWORD
Set-RegValue -Path 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\DriverSearching' -Name 'SearchOrderConfig' -Value 0 -Type REG_DWORD

Write-Host 'Politica de bloqueio de drivers aplicada com sucesso.' -ForegroundColor Green
