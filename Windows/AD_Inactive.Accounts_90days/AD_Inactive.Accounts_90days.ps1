# ==============================================================================
# Script: AD_Inactive.Accounts_90days.ps1
# Funcao: Auditoria de Contas Inativas e Desabilitadas no Active Directory
#
# IMPORTANTE: Ao realizar qualquer alteracao na logica ou compatibilidade,
# atualize a variavel $ScriptVersion abaixo e a data do LOG de alteracoes.
# O versionamento semantico deve estar ajustado para seguir a progressao
# decimal definida (1.0.x para correcoes/ajustes e 1.x.0 para novas funcionalidades).
#
# Versao Inicial : 1.0.0 - 2026-09-22 (Criacao conforme diretrizes de auditoria)
# Versao 1.0.1   : 2026-09-23 (Correcoes de parser, contadores e try/catch)
# Versao 1.0.2   : 2026-09-23 (Parametrizacao do periodo de inatividade)
# Versao 1.0.3   : 2026-09-23 (Banner AUDCID, variaveis centralizadas no topo)
# Versao 1.0.4   : 2026-09-23 (Pasta de relatorios dinamica, relativa ao script) [GOLD]
# Versao 1.1.0   : 2026-09-23 (Regras independentes: Inativa e Desabilitada
#                              avaliadas separadamente. Contadores podem se
#                              sobrepor e o resumo reflete isso.)
# Versao Atual   : 1.1.1 - 2026-09-23 (Reordenacao das colunas do CSV para
#                                       melhor leitura: identificacao -> status -> dados)
#
# Compatibilidade: PowerShell 5.1 | Windows Server 2016+ | Modulo ActiveDirectory nativo
# Execucao       : Domain Admin em sessao com acesso a um DC
#
# AJUSTE RAPIDO: Para alterar o periodo de inatividade, modifique APENAS a
# variavel $DiasInatividade na secao [1] METADADOS E VARIAVEIS GLOBAIS.
# ==============================================================================


# ==============================================================================
# [1] METADADOS E VARIAVEIS GLOBAIS
# ==============================================================================

# --- [1.1] Metadados do script ---
$ScriptVersion = "1.1.1"

# --- [1.2] Parametros de auditoria ---
# >>> AJUSTE AQUI O PERIODO DE INATIVIDADE (em dias) <<<
$DiasInatividade = 90

# --- [1.3] Contexto de execucao (host, usuario, dominio) ---
$StartTime   = Get-Date
$DataCorte   = $StartTime.AddDays(-$DiasInatividade)
$Timestamp   = $StartTime.ToString("yyyyMMdd_HHmmss")
$Hostname    = $env:COMPUTERNAME
$CurrentUser = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name

# --- [1.4] Estrutura de diretorios de saida (dinamica, relativa ao script) ---
# A pasta de relatorios e criada no mesmo diretorio onde o script esta salvo.
# Fallback: se $PSScriptRoot estiver vazio (execucao inline no console),
# usa o diretorio atual de trabalho.
if ([string]::IsNullOrWhiteSpace($PSScriptRoot)) {
    $ScriptDir    = (Get-Location).Path
    $ModoExecucao = "Inline (fallback: diretorio atual)"
} else {
    $ScriptDir    = $PSScriptRoot
    $ModoExecucao = "Script ($PSScriptRoot)"
}

$BaseDir = Join-Path -Path $ScriptDir -ChildPath "AUDCID"

# --- [1.5] Contadores de auditoria ---
# ATENCAO: a partir da v1.1.0, as categorias NAO sao mutuamente exclusivas.
# Uma conta pode ser contada simultaneamente em $CountInativas e $CountDesabilitadas.
$CountProcessadas   = 0
$CountDesabilitadas = 0
$CountInativas      = 0

# --- [1.6] Contas de sistema ignoradas na auditoria ---
$ContasExcluidas = @('krbtgt','Guest','DefaultAccount','WDAGUtilityAccount')


# ==============================================================================
# [2] BANNER E CONFIRMACAO DO USUARIO
# ==============================================================================

Clear-Host
Write-Host "=====================================================================" -ForegroundColor Cyan
Write-Host " AUDITORIA DE CONTAS INATIVAS E DESABILITADAS" -ForegroundColor Yellow
Write-Host "---------------------------------------------------------------------" -ForegroundColor Cyan
Write-Host (" AUDCID Versao ............: {0}" -f $ScriptVersion) -ForegroundColor White
Write-Host (" Tempo Min. de Inatividade.: {0} dias" -f $DiasInatividade) -ForegroundColor White
Write-Host "---------------------------------------------------------------------" -ForegroundColor Cyan
Write-Host (" Diretorio do Script ......: {0}" -f $ScriptDir) -ForegroundColor White
Write-Host (" Diretorio de Relatorios ..: {0}" -f $BaseDir) -ForegroundColor White
Write-Host "=====================================================================" -ForegroundColor Cyan
Write-Host " Este script realizara uma consulta de leitura massiva no AD DS."
Write-Host " Nenhuma alteracao de estado ou atributo sera realizada."
Write-Host " "
Write-Host "[!] AVISO DE RISCO: A consulta extraira dados do dominio atual." -ForegroundColor Red
Write-Host "=====================================================================" -ForegroundColor Cyan

$Confirmacao = Read-Host "Deseja prosseguir com a execucao? (S/N)"
if ($Confirmacao -notmatch "^[Ss]") {
    Write-Host "Operacao cancelada pelo usuario." -ForegroundColor Yellow
    exit
}


# ==============================================================================
# [3] INICIALIZACAO DO DOMINIO E DO DIRETORIO DE RELATORIOS
# ==============================================================================

# --- [3.1] Coleta de informacoes do dominio ---
try {
    $DomainInfo = Get-ADDomain -ErrorAction Stop
    $DomainName = $DomainInfo.Name
} catch {
    Write-Host "[ERRO] Falha ao consultar o dominio atual: $_" -ForegroundColor Red
    exit 1
}

# --- [3.2] Criacao do diretorio de relatorios ---
$ReportDir = Join-Path -Path $BaseDir -ChildPath ("{0}_{1}" -f $DomainName, $Timestamp)

if (-not (Test-Path $ReportDir)) {
    try {
        New-Item -ItemType Directory -Path $ReportDir -Force -ErrorAction Stop | Out-Null
    } catch {
        Write-Host "[ERRO] Nao foi possivel criar o diretorio de relatorios: $_" -ForegroundColor Red
        exit 1
    }
}

$CsvPath = Join-Path -Path $ReportDir -ChildPath ("RelatorioContas_{0}dias_{1}.csv" -f $DiasInatividade, $Timestamp)
$LogPath = Join-Path -Path $ReportDir -ChildPath ("Execucao_{0}.log" -f $Timestamp)


# ==============================================================================
# [4] FUNCAO DE LOG
# ==============================================================================

function Write-Log {
    param (
        [Parameter(Mandatory = $true)]
        [string]$Message
    )
    $LogTime = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
    $LogLine = "[$LogTime] $Message"
    Add-Content -Path $LogPath -Value $LogLine
}

Write-Log "Iniciando script de auditoria - Versao: $ScriptVersion"
Write-Log "Host: $Hostname | Usuario: $CurrentUser | Dominio: $DomainName"
Write-Log "Modo de execucao: $ModoExecucao"
Write-Log "Diretorio do script: $ScriptDir"
Write-Log "Diretorio de relatorios: $BaseDir"
Write-Log "Periodo de inatividade configurado: $DiasInatividade dias"
Write-Log "Data de corte para inatividade: $($DataCorte.ToString('yyyy-MM-dd'))"
Write-Log "ATENCAO: regras Inativa e Desabilitada sao avaliadas de forma independente."


# ==============================================================================
# [5] COLETA DE DADOS NO ACTIVE DIRECTORY
# ==============================================================================

Write-Host "`n[*] Coletando dados no Active Directory... Isso pode levar alguns minutos." -ForegroundColor Green
Write-Log "Iniciando consulta ao Active Directory usando Get-ADUser."

$ADUsers = @()
try {
    $ADUsers = Get-ADUser -Filter * -Properties UserPrincipalName, Enabled, Description, DisplayName, Surname, MemberOf, LastLogonDate, whenCreated -ErrorAction Stop
} catch {
    Write-Log "ERRO ao consultar o Active Directory: $_"
    Write-Host "[ERRO] Falha na consulta ao AD: $_" -ForegroundColor Red
    exit 1
}


# ==============================================================================
# [6] PROCESSAMENTO DAS REGRAS DE AUDITORIA
# ==============================================================================
# NOTA: a partir da v1.1.0, as regras [6.2] e [6.3] sao avaliadas de forma
# INDEPENDENTE. Uma conta desabilitada que tambem esteja inativa sera marcada
# como "Sim" nas duas colunas do relatorio.

$Results = @()

Write-Host "[*] Processando as regras de validacao..." -ForegroundColor Green

foreach ($User in $ADUsers) {

    # --- [6.1] Ignora contas de sistema ---
    if ($ContasExcluidas -contains $User.SamAccountName) {
        continue
    }

    $CountProcessadas++

    $IsInativa      = $false
    $IsDesabilitada = $false

    # --- [6.2] Regra 1: Conta desabilitada (avaliada SEMPRE, independente de inatividade) ---
    if ($User.Enabled -eq $false) {
        $IsDesabilitada = $true
        $CountDesabilitadas++
    }

    # --- [6.3] Regra 2: Conta inativa ha mais de X dias (avaliada SEMPRE, independente de Enabled) ---
    # [6.3.a] Sem logon registrado, mas criada ha mais de X dias (evita pegar contas recem-criadas)
    if ($null -eq $User.LastLogonDate -and $User.whenCreated -lt $DataCorte) {
        $IsInativa = $true
        $CountInativas++
    }
    # [6.3.b] Com logon registrado anterior a data de corte
    elseif ($null -ne $User.LastLogonDate -and $User.LastLogonDate -lt $DataCorte) {
        $IsInativa = $true
        $CountInativas++
    }

    # --- [6.4] Se atender a qualquer criterio, adiciona ao relatorio ---
    if ($IsInativa -or $IsDesabilitada) {

        # Tratamento dos Grupos (DN -> Nome simples, separado por "; ")
        $GroupNames = ""
        if ($null -ne $User.MemberOf) {
            $GroupNames = ($User.MemberOf | ForEach-Object {
                ($_ -split ',')[0] -replace '^CN=', ''
            }) -join "; "
        }

        # Textos auxiliares
        $InativaTxt      = if ($IsInativa)      { "Sim" } else { "Nao" }
        $DesabilitadaTxt = if ($IsDesabilitada) { "Sim" } else { "Nao" }

        # Ordem das colunas: identificacao -> status -> dados -> grupos
        $Row = [PSCustomObject]@{
            "UPN"                            = $User.UserPrincipalName
            "SamAccount"                     = $User.SamAccountName
            "Inativa +$DiasInatividade`dias" = $InativaTxt
            "Desabilitada"                   = $DesabilitadaTxt
            "Full Name"                      = $User.DisplayName
            "Name"                           = $User.Name
            "Surname"                        = $User.Surname
            "LastLogonDate"                  = $User.LastLogonDate
            "WhenCreated"                    = $User.whenCreated
            "Descricao"                      = $User.Description
            "DistinguishedName"              = $User.DistinguishedName
            "Grupos"                         = $GroupNames
        }

        $Results += $Row
    }
}

Write-Log "Processamento concluido. Exportando dados para CSV."


# ==============================================================================
# [7] EXPORTACAO DO RELATORIO CSV
# ==============================================================================

if (@($Results).Count -gt 0) {
    try {
        $Results | Export-Csv -Path $CsvPath -NoTypeInformation -Encoding UTF8 -Delimiter ";" -ErrorAction Stop
        Write-Log "Arquivo CSV gerado com sucesso em: $CsvPath"
    } catch {
        Write-Log "ERRO ao exportar CSV: $_"
        Write-Host "[ERRO] Falha ao exportar o CSV: $_" -ForegroundColor Red
    }
} else {
    Write-Log "Nenhuma conta inativa ou desabilitada foi encontrada."
    Write-Host "`n[!] Nenhuma conta atendeu aos criterios. Nenhum dado para exportar." -ForegroundColor Yellow
}


# ==============================================================================
# [8] FINALIZACAO E SUMARIO
# ==============================================================================

$EndTime       = Get-Date
$ExecutionTime = New-TimeSpan -Start $StartTime -End $EndTime
$TimeFormatted = "{0:mm} min {0:ss} seg" -f $ExecutionTime

Write-Log "Script finalizado em $TimeFormatted."
Write-Log "Total de linhas no relatorio: $(@($Results).Count)"

Write-Host "`n# ------------------------------------------------------------" -ForegroundColor Cyan
Write-Host "- Nome do Script e versao : AD_Inactive.Accounts_90days.ps1 - v$ScriptVersion"
Write-Host "- Data                    : $($EndTime.ToString('dd/MM/yyyy HH:mm:ss'))"
Write-Host "- Hostname executado      : $Hostname"
Write-Host "# ------------------------------------------------------------" -ForegroundColor Cyan
Write-Host "- Login do Usuario        : $CurrentUser"
Write-Host "- Tempo de execucao       : $TimeFormatted"
Write-Host ""
Write-Host "- Nome do Dominio         : $DomainName"
Write-Host "- Periodo de Inatividade  : $DiasInatividade dias"
Write-Host "- Total de Contas Proc.   : $CountProcessadas"
Write-Host "- Contas Desabilitadas    : $CountDesabilitadas"
Write-Host "- Contas Inativas +$DiasInatividade Dias: $CountInativas"
Write-Host "  (Categorias NAO exclusivas - uma conta pode estar nas duas)" -ForegroundColor DarkGray
Write-Host ""
Write-Host ("- Diretorio do Script    : {0}" -f $ScriptDir)
Write-Host ("- Modo de Execucao       : {0}" -f $ModoExecucao)
Write-Host "# ------------------------------------------------------------" -ForegroundColor Cyan
Write-Host "Os arquivos foram salvos em: $ReportDir" -ForegroundColor Green
Write-Host "Verifique os arquivos CSV e LOG para mais detalhes."
