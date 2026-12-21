# Gerador de pacote offline versionado do CLI Master Win
# Gera CLI-Master-Win-v<versao>.zip na pasta raiz contendo apenas
# os arquivos necessarios para execucao offline (sem docs, Git ou pasta outros).

$ErrorActionPreference = "Stop"

$baseDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
$mainScript = Join-Path $baseDir "CLI-Master-Win.ps1"

if (-not (Test-Path -LiteralPath $mainScript -PathType Leaf)) {
    Write-Host "[ERRO] Arquivo CLI-Master-Win.ps1 nao encontrado em: $baseDir" -ForegroundColor Red
    exit 1
}

# Extrai a versao automaticamente de $script:ToolVersion
$scriptText = [System.IO.File]::ReadAllText($mainScript, [System.Text.Encoding]::UTF8)
$verMatch = [regex]::Match($scriptText, '\$script:ToolVersion\s*=\s*"([^"]+)"')
if (-not $verMatch.Success) {
    Write-Host "[ERRO] Nao foi possivel identificar `$script:ToolVersion em CLI-Master-Win.ps1." -ForegroundColor Red
    exit 1
}
$version = $verMatch.Groups[1].Value.Trim()

$packageName = "CLI-Master-Win-v$version"
$zipPath = Join-Path $baseDir "$packageName.zip"
$stageRoot = Join-Path $env:TEMP ("cli-pkg-" + [guid]::NewGuid().ToString("N"))
$stageDir = Join-Path $stageRoot $packageName

# Apenas itens essenciais para execucao offline
$includeFiles = @("CLI-Master-Win.ps1", "Iniciar.bat")
$includeDirs = @("scripts", "apps", "libs", "tools")

Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "  Gerador de Pacote Offline - CLI Master Win v$version" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host ""

try {
    New-Item -ItemType Directory -Path $stageDir -Force | Out-Null

    foreach ($f in $includeFiles) {
        $src = Join-Path $baseDir $f
        if (-not (Test-Path -LiteralPath $src -PathType Leaf)) {
            throw "Arquivo obrigatorio nao encontrado: $f"
        }
        Copy-Item -LiteralPath $src -Destination (Join-Path $stageDir $f) -Force
        Write-Host "  [+] Arquivo: $f" -ForegroundColor Gray
    }

    foreach ($d in $includeDirs) {
        $srcDir = Join-Path $baseDir $d
        if (Test-Path -LiteralPath $srcDir -PathType Container) {
            $dstDir = Join-Path $stageDir $d
            Copy-Item -LiteralPath $srcDir -Destination $dstDir -Recurse -Force
            $cnt = @(Get-ChildItem -LiteralPath $dstDir -Recurse -File).Count
            Write-Host "  [+] Pasta:   $d\ ($cnt arquivos)" -ForegroundColor Gray
        }
        else {
            Write-Host "  [!] Pasta ausente (ignorada): $d\" -ForegroundColor Yellow
        }
    }

    if (Test-Path -LiteralPath $zipPath -PathType Leaf) {
        Write-Host ""
        Write-Host "  [*] Removendo pacote anterior: $packageName.zip" -ForegroundColor Yellow
        Remove-Item -LiteralPath $zipPath -Force
    }

    Write-Host ""
    Write-Host "  Compactando arquivos..." -ForegroundColor Cyan
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::CreateFromDirectory(
        $stageDir,
        $zipPath,
        [System.IO.Compression.CompressionLevel]::Optimal,
        $true
    )

    $totalFiles = @(Get-ChildItem -LiteralPath $stageDir -Recurse -File).Count
    $zipSizeMB = [math]::Round(((Get-Item -LiteralPath $zipPath).Length / 1MB), 2)

    Write-Host ""
    Write-Host "============================================================" -ForegroundColor Green
    Write-Host "  Pacote gerado com sucesso!" -ForegroundColor Green
    Write-Host "  Arquivo:  $packageName.zip" -ForegroundColor White
    Write-Host "  Local:    $zipPath" -ForegroundColor White
    Write-Host "  Arquivos: $totalFiles" -ForegroundColor White
    Write-Host "  Tamanho:  $zipSizeMB MB" -ForegroundColor White
    Write-Host "============================================================" -ForegroundColor Green
}
catch {
    Write-Host ""
    Write-Host "[ERRO] Falha ao gerar o pacote: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
finally {
    if (Test-Path -LiteralPath $stageRoot) {
        Remove-Item -LiteralPath $stageRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
