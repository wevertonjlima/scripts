# ==============================================================================
# Script: Criar-ArquivosAntigosTeste.ps1
# Funcao: Criar arquivos de teste com marcas temporais (timestamps) retroativas
# 
# IMPORTANTE: Ao realizar qualquer alteracao na logica ou compatibilidade, 
# atualize a variavel $ScriptVersion abaixo e a data do LOG de alteracoes.
# O versionamento semantico deve estar ajustado para seguir a progressao 
# decimal ($1.0.x$ para correcoes/ajustes e $1.x.0$ para novas funcionalidades).
#
# Versao Inicial: 1.0.0
# Informar ultima alteracao: 2026-08-18 (Versao inicial do script)
# ==============================================================================

# --- [0] METADADOS E VERSAO ---
$ScriptVersion = "1.0.0"

# --- [1] FUNCOES ---

function Show-Header {
    <#
    .SYNOPSIS
        Limpa a tela e exibe o banner principal do script.
    #>
    Clear-Host
    Write-Host "==============================================================================" -ForegroundColor Cyan
    Write-Host "       GERADOR DE ARQUIVOS DE TESTE PARA AMBIENTES DE ARQUIVAMENTO           " -ForegroundColor White
    Write-Host "       Versao do Script: $ScriptVersion                                       " -ForegroundColor Gray
    Write-Host "==============================================================================" -ForegroundColor Cyan
    Write-Host ""
}

function Get-TargetDate {
    <#
    .SYNOPSIS
        Solicita e valida a entrada do usuario para determinar a data de destino.
    #>
    param()

    $isValid = $false
    $targetDate = $null

    while (-not $isValid) {
        Write-Host "Informe a quantidade de dias atras o arquivo deve ser criado ou digite a data que ele tera no formato dd/mm/yyyy:" -ForegroundColor Yellow
        $inputData = Read-Host "> "

        # Verifica se a entrada e um número de dias inteiro positivo
        if ($inputData -match '^\d+$') {
            $days = [int]$inputData
            $targetDate = (Get-Date).AddDays(-$days)
            $isValid = $true
        }
        else {
            # Tenta converter a string digitada no formato de data dd/mm/yyyy
            try {
                $targetDate = [DateTime]::ParseExact($inputData, "dd/MM/yyyy", $null)
                $isValid = $true
            }
            catch {
                Write-Host "[ERRO] Entrada invalida. Digite um numero de dias valido ou a data no formato dd/mm/yyyy." -ForegroundColor Red
                Write-Host ""
            }
        }
    }

    return $targetDate
}

function Get-FileQuantity {
    <#
    .SYNOPSIS
        Solicita e valida a quantidade de arquivos a serem criados (1 a 10).
    #>
    param()

    $isValid = $false
    $quantity = 0

    while (-not $isValid) {
        Write-Host ""
        Write-Host "Deseja criar quantos arquivos? (escolha entre 1 a 10)" -ForegroundColor Yellow
        $inputQuantity = Read-Host "> "

        if ($inputQuantity -match '^\d+$') {
            $quantity = [int]$inputQuantity
            if ($quantity -ge 1 -and $quantity -le 10) {
                $isValid = $true
            }
            else {
                Write-Host "[ERRO] Escolha um numero entre 1 e 10." -ForegroundColor Red
            }
        }
        else {
            Write-Host "[ERRO] Digite apenas numeros inteiros." -ForegroundColor Red
        }
    }

    return $quantity
}

# --- [2] EXECUCAO PRINCIPAL ---

# Limpeza e Banner
Show-Header

# AVISO DE RISCO E CONFIRMACAO
Write-Host "[AVISO DE RISCO]" -ForegroundColor Yellow
Write-Host "Este script criara arquivos de teste gravando atributos retroativos de data no sistema de arquivos local." -ForegroundColor Yellow
Write-Host "Certifique-se de que a pasta atual nao contem rotinas automatizadas de producao que possam ser afetadas." -ForegroundColor Yellow
Write-Host ""

$confirm = Read-Host "Deseja continuar com a execucao? (S/N)"
if ($confirm -ne 'S' -and $confirm -ne 's') {
    Write-Host ""
    Write-Host "Operacao cancelada pelo usuario." -ForegroundColor Gray
    exit
}

Write-Host ""

# Obter data base e quantidade de arquivos
$targetDate = Get-TargetDate
$fileCount = Get-FileQuantity

# Identificar o caminho de execucao de forma agnostica
$executionPath = $PSScriptRoot
if ([string]::IsNullOrEmpty($executionPath)) {
    # Fallback para caso o script seja executado linha a linha ou terminal interativo
    $executionPath = (Get-Location).Path
}

Write-Host ""
Write-Host "==============================================================================" -ForegroundColor Cyan
Write-Host "Criando arquivos na pasta: $executionPath" -ForegroundColor White
Write-Host "Data que sera aplicada: $($targetDate.ToString('dd/MM/yyyy HH:mm:ss'))" -ForegroundColor White
Write-Host "==============================================================================" -ForegroundColor Cyan
Write-Host ""

# Loop para criacao e modificacao das propriedades dos arquivos
for ($i = 1; $i -le $fileCount; $i++) {
    
    # Formata o numero do arquivo com zero a esquerda (01 a 10)
    $indexFormatted = "{0:D2}" -f $i
    $fileName = "FilenameTest-$indexFormatted.log"
    $filePath = Join-Path -Path $executionPath -ChildPath $fileName

    try {
        # Criacao do arquivo com conteudo simples
        New-Item -Path $filePath -ItemType File -Value "Conteudo de teste para rotina de arquivamento. Criado em: $(Get-Date)" -Force | Out-Null

        # Alteracao das marcas temporais do sistema de arquivos NTFS
        (Get-Item $filePath).CreationTime = $targetDate
        (Get-Item $filePath).LastWriteTime = $targetDate
        (Get-Item $filePath).LastAccessTime = $targetDate

        Write-Host "[OK] Arquivo criado com sucesso: $fileName" -ForegroundColor Green
    }
    catch {
        Write-Host "[ERRO] Falha ao processar o arquivo $fileName : $_" -ForegroundColor Red
    }
}

Write-Host ""
Write-Host "Processo concluido com sucesso!" -ForegroundColor Cyan
