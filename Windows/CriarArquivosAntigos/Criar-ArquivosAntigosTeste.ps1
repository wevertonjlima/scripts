# ==============================================================================
# Script: Criar-ArquivosAntigosTeste.ps1
# Versao: 1.1.0 (2026-08-18)
# ==============================================================================

$ScriptVersion = "1.1.0"

# --- [1] FUNCOES DE SUPORTE ---

function Show-Header {
    Clear-Host
    Write-Host "==============================================================================" -ForegroundColor Cyan
    Write-Host "       GERADOR DE ARQUIVOS DE TESTE PARA AMBIENTES DE ARQUIVAMENTO            " -ForegroundColor White
    Write-Host "       Versao do Script: $ScriptVersion                                       " -ForegroundColor Gray
    Write-Host "==============================================================================" -ForegroundColor Cyan
    Write-Host ""
}

function Get-TargetDate {
    while ($true) {
        Write-Host "Informe a quantidade de dias atras ou a data no formato dd/mm/yyyy:" -ForegroundColor Yellow
        $inputData = Read-Host "> "

        if ($inputData -match '^\d+$') { return (Get-Date).AddDays(-[int]$inputData) }
        
        try { return [DateTime]::ParseExact($inputData, "dd/MM/yyyy", $null) } 
        catch { Write-Host "[ERRO] Entrada invalida. Use um numero inteiro ou dd/mm/yyyy.`n" -ForegroundColor Red }
    }
}

function Get-FileQuantity {
    while ($true) {
        Write-Host "`nDeseja criar quantos arquivos? (1 a 10)" -ForegroundColor Yellow
        $input = Read-Host "> "
        if ($input -match '^\d+$' -and [int]$input -ge 1 -and [int]$input -le 10) { return [int]$input }
        Write-Host "[ERRO] Digite um numero inteiro entre 1 e 10." -ForegroundColor Red
    }
}

# --- [2] EXECUCAO PRINCIPAL ---

Show-Header

Write-Host "[AVISO DE RISCO]" -ForegroundColor Yellow
Write-Host "Este script criara arquivos de teste gravando atributos retroativos no sistema de arquivos.`n" -ForegroundColor Yellow

$confirm = Read-Host "Deseja continuar com a execucao? (S/N)"
if ($confirm -notmatch '^[Ss]$') { Write-Host "`nOperacao cancelada pelo usuario." -ForegroundColor Gray; exit }

$targetDate = Get-TargetDate
$fileCount = Get-FileQuantity
$executionPath = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }

Write-Host "`n==============================================================================" -ForegroundColor Cyan
Write-Host "Caminho: $executionPath" -ForegroundColor White
Write-Host "Data Aplicada: $($targetDate.ToString('yyyy-MM-dd HH:mm:ss'))" -ForegroundColor White
Write-Host "==============================================================================" -ForegroundColor Cyan
Write-Host ""

# --- [3] PROCESSAMENTO DOS ARQUIVOS ---

for ($i = 1; $i -le $fileCount; $i++) {
    $fileName = "ArchiveFileTest_{0}_{1:D2}.txt" -f $targetDate.ToString('yyyy-MM-dd'), $i
    $filePath = Join-Path -Path $executionPath -ChildPath $fileName

    try {
        $file = New-Item -Path $filePath -ItemType File -Value "Conteudo de teste para arquivamento. Criado em: $(Get-Date)" -Force
        $file.CreationTime = $targetDate
        $file.LastWriteTime = $targetDate
        $file.LastAccessTime = $targetDate

        Write-Host "[OK] Arquivo criado com sucesso: $fileName" -ForegroundColor Green
    }
    catch {
        Write-Host "[ERRO] Falha ao processar o arquivo $fileName : $_" -ForegroundColor Red
    }
}

Write-Host "`nProcesso concluido com sucesso!" -ForegroundColor Cyan
