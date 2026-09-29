# ==============================================================================
# Author: Weverton Lima <wevertonjlima@gmail.com>
# Script: AUDCID_90dias.ps1
# Funcao: Auditoria de Contas Inativas e Desabilitadas no Active Directory
# ------------------------------------------------------------------------------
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
#                              avaliadas separadamente.)
# Versao 1.1.1   : 2026-09-23 (Reordenacao das colunas do CSV) [GOLD anterior]
# Versao 1.2.0   : 2026-09-25 (Sumario com 4 categorias mutuamente exclusivas
#                              (A/B/C/D) + pergunta interativa do periodo de
#                              inatividade apos a confirmacao S/N.) [GOLD anterior]
# Versao 1.3.0   : 2026-09-25 (Colunas de status mutuamente exclusivas no CSV:
#                              'Inativa +Xdias' | 'Desabilitada' |
#                              'Inativa e Desabilitada'. O sufixo '+Xdias' foi
#                              mantido na primeira coluna para rastreabilidade
#                              do periodo de corte usado na execucao.)
# Versao Atual   : 1.4.0 - 2026-09-29 (Padronizacao de paths e nomes de arquivos
#                              alinhada ao script irmao AUDCiDQ:
#                              - Estrutura: (ScriptDir)\(dns_domain)\
#                              - CSV:  AUDCID_(dns)_(timestamp).csv
#                              - LOG:  AUDCID_(dns)_(timestamp).log
#                              - Timestamp: yyyy-MM-dd--HH-mm
#                              Adicao de $ScriptName, aviso de Modo
#                              Administrador no banner e caminhos completos
#                              no sumario final.)
#
# Compatibilidade: PowerShell 5.1 | Windows Server 2016+ | Modulo ActiveDirectory nativo
# Execucao       : Domain Admin | PowerShell elevado recomendado |
#                  sessao com acesso a um DC
#
# AJUSTE RAPIDO: O periodo de inatividade padrao e definido em $DiasInatividade
# (secao [1.2]). Durante a execucao o usuario pode sobrescrever o valor
# pressionando um numero ou apenas Enter para usar o padrao.
# ==============================================================================


# ==============================================================================
# [1] METADADOS E VARIAVEIS GLOBAIS
# ==============================================================================

# --- [1.1] Metadados do script ---
$ScriptVersion = "1.4.0"
$ScriptName    = "AUDCID_90dias.ps1"

# --- [1.2] Parametros de auditoria ---
# >>> VALOR PADRAO DO PERIODO DE INATIVIDADE (em dias) <<<
# Pode ser sobrescrito pelo usuario durante a execucao.
$DiasInatividade = 90

# --- [1.3] Contexto de execucao (host, usuario, dominio) ---
# Timestamp no formato yyyy-MM-dd--HH-mm (ex: 2026-09-29--16-23)
$StartTime   = Get-Date
$DataCorte   = $StartTime.AddDays(-$DiasInatividade)
$Timestamp   = $StartTime.ToString("yyyy-MM-dd--HH-mm")
$Hostname    = $env:COMPUTERNAME
$CurrentUser = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name

# --- [1.4] Estrutura de diretorios (raiz dinamica, relativa ao script) ---
if ([string]::IsNullOrWhiteSpace($PSScriptRoot)) {
    $ScriptDir    = (Get-Location).Path
    $ModoExecucao = "Inline (fallback: diretorio atual)"
} else {
    $ScriptDir    = $PSScriptRoot
    $ModoExecucao = "Script ($PSScriptRoot)"
}

# --- [1.5] Contadores de auditoria (categorias mutuamente exclusivas) ---
# A = Apenas Inativas          (Inativa = Sim, Desabilitada = Nao)
# B = Apenas Desabilitadas     (Inativa = Nao, Desabilitada = Sim)
# C = Desabilitadas e Inativas (Inativa = Sim, Desabilitada = Sim)
# D = Total de contas no AD    (apos exclusoes de sistema)
# Relacao esperada: A + B + C <= D
$CountApenasInativas      = 0   # A
$CountApenasDesabilitadas = 0   # B
$CountDesabEInativas      = 0   # C
$CountTotalAD             = 0   # D

# --- [1.6] Contas de sistema ignoradas na auditoria ---
$ContasExcluidas = @('krbtgt','Guest','DefaultAccount','WDAGUtilityAccount')


# ==============================================================================
# [2] BANNER, CONFIRMACAO E PARAMETRO INTERATIVO DE DIAS
# ==============================================================================

Clear-Host
Write-Host "=====================================================================" -ForegroundColor Cyan
Write-Host " AUDITORIA DE CONTAS INATIVAS E DESABILITADAS" -ForegroundColor Yellow
Write-Host "---------------------------------------------------------------------" -ForegroundColor Cyan
Write-Host (" AUDCID Versao ............: {0}" -f $ScriptVersion) -ForegroundColor White
Write-Host (" Tempo Min. de Inatividade.: {0} dias (padrao)" -f $DiasInatividade) -ForegroundColor White
Write-Host "---------------------------------------------------------------------" -ForegroundColor Cyan
Write-Host (" Diretorio do Script ......: {0}" -f $ScriptDir) -ForegroundColor White
Write-Host "=====================================================================" -ForegroundColor Cyan
Write-Host " Este script realizara uma consulta de leitura massiva no AD DS."
Write-Host " Nenhuma alteracao de estado ou atributo sera realizada."
Write-Host " "
Write-Host "[!] RECOMENDACAO: execute o PowerShell como Administrador." -ForegroundColor Red
Write-Host "    Embora o AUDCID seja somente leitura, a consulta massiva ao" -ForegroundColor Red
Write-Host "    AD DS pode exigir privilegios elevados para retornar todos" -ForegroundColor Red
Write-Host "    os atributos das contas." -ForegroundColor Red
Write-Host " "
Write-Host "[!] AVISO DE RISCO: A consulta extraira dados do dominio atual." -ForegroundColor Red
Write-Host "=====================================================================" -ForegroundColor Cyan

# --- [2.1] Confirmacao de execucao ---
$Confirmacao = Read-Host "Deseja prosseguir com a execucao? (S/N)"
if ($Confirmacao -notmatch "^[Ss]") {
    Write-Host "Operacao cancelada pelo usuario." -ForegroundColor Yellow
    exit
}

# --- [2.2] Pergunta interativa do periodo de inatividade ---
# Pressionar Enter mantem o valor padrao definido em $DiasInatividade.
Write-Host ""
$DiasInput = Read-Host ("Informe o periodo de inatividade em dias (Enter = {0})" -f $DiasInatividade)

if ([string]::IsNullOrWhiteSpace($DiasInput)) {
    Write-Host ("[*] Utilizando o valor padrao: {0} dias." -f $DiasInatividade) -ForegroundColor Green
}
elseif ($DiasInput -match '^\d+$' -and [int]$DiasInput -gt 0) {
    $DiasInatividade = [int]$DiasInput
    Write-Host ("[*] Periodo de inatividade definido pelo usuario: {0} dias." -f $DiasInatividade) -ForegroundColor Green
}
else {
    Write-Host ("[!] Valor invalido ('{0}'). Utilizando o padrao: {1} dias." -f $DiasInput, $DiasInatividade) -ForegroundColor Yellow
}

# --- [2.3] Recalculo da data de corte com o valor efetivo ---
$DataCorte = $StartTime.AddDays(-$DiasInatividade)


# ==============================================================================
# [3] INICIALIZACAO DO DOMINIO E DO DIRETORIO DE RELATORIOS
# ==============================================================================

# --- [3.1] Coleta de informacoes do dominio ---
try {
    $DomainInfo = Get-ADDomain -ErrorAction Stop
    $DomainName = $DomainInfo.DNSRoot
} catch {
    Write-Host "[ERRO] Falha ao consultar o dominio atual: $_" -ForegroundColor Red
    exit 1
}

# --- [3.2] Criacao do diretorio de relatorios: (ScriptDir)\(dns_domain)\ ---
$ReportDir = Join-Path -Path $ScriptDir -ChildPath $DomainName

if (-not (Test-Path $ReportDir)) {
    try {
        New-Item -ItemType Directory -Path $ReportDir -Force -ErrorAction Stop | Out-Null
    } catch {
        Write-Host "[ERRO] Nao foi possivel criar o diretorio de relatorios: $_" -ForegroundColor Red
        exit 1
    }
}

# --- [3.3] Definicao dos caminhos de CSV e LOG ---
$BaseName = "AUDCID_{0}_{1}" -f $DomainName, $Timestamp
$CsvPath  = Join-Path -Path $ReportDir -ChildPath ("{0}.csv" -f $BaseName)
$LogPath  = Join-Path -Path $ReportDir -ChildPath ("{0}.log" -f $BaseName)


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

Write-Log "Iniciando script de auditoria - Script: $ScriptName - Versao: $ScriptVersion"
Write-Log "Host: $Hostname | Usuario: $CurrentUser | Dominio: $DomainName"
Write-Log "Modo de execucao: $ModoExecucao"
Write-Log "Diretorio do script: $ScriptDir"
Write-Log "Diretorio de relatorios: $ReportDir"
Write-Log "Periodo de inatividade efetivo: $DiasInatividade dias"
Write-Log "Data de corte para inatividade: $($DataCorte.ToString('yyyy-MM-dd'))"
Write-Log "Sumario: categorias mutuamente exclusivas (A/B/C/D)."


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
# Categorias mutuamente exclusivas:
#   A = Apenas Inativas
#   B = Apenas Desabilitadas
#   C = Desabilitadas e Inativas
# Contas que nao se encaixam em A, B ou C sao consideradas "saudaveis"
# e entram apenas no total D.
#
# As colunas do CSV refletem essas categorias:
#   "Inativa +Xdias"         -> Sim apenas se for categoria A
#   "Desabilitada"           -> Sim apenas se for categoria B
#   "Inativa e Desabilitada" -> Sim apenas se for categoria C

$Results = @()

Write-Host "[*] Processando as regras de validacao..." -ForegroundColor Green

foreach ($User in $ADUsers) {

    # --- [6.1] Ignora contas de sistema ---
    if ($ContasExcluidas -contains $User.SamAccountName) {
        continue
    }

    # --- [6.2] Contador total (D) - apos exclusoes de sistema ---
    $CountTotalAD++

    $IsInativa      = $false
    $IsDesabilitada = $false

    # --- [6.3] Avaliacao independente dos dois criterios ---
    # Criterio 1: Conta desabilitada
    if ($User.Enabled -eq $false) {
        $IsDesabilitada = $true
    }

    # Criterio 2: Conta inativa ha mais de X dias
    # [6.3.a] Sem logon registrado, mas criada ha mais de X dias
    if ($null -eq $User.LastLogonDate -and $User.whenCreated -lt $DataCorte) {
        $IsInativa = $true
    }
    # [6.3.b] Com logon registrado anterior a data de corte
    elseif ($null -ne $User.LastLogonDate -and $User.LastLogonDate -lt $DataCorte) {
        $IsInativa = $true
    }

    # --- [6.4] Classificacao em categoria mutuamente exclusiva (A, B ou C) ---
    $ApenasInativa      = $IsInativa      -and (-not $IsDesabilitada)   # A
    $ApenasDesabilitada = $IsDesabilitada -and (-not $IsInativa)        # B
    $InativaEDesab      = $IsInativa      -and $IsDesabilitada          # C

    if ($ApenasInativa)      { $CountApenasInativas++ }
    if ($ApenasDesabilitada) { $CountApenasDesabilitadas++ }
    if ($InativaEDesab)      { $CountDesabEInativas++ }

    # --- [6.5] Se atender a qualquer criterio, adiciona ao relatorio ---
    if ($IsInativa -or $IsDesabilitada) {

        # Tratamento dos Grupos (DN -> Nome simples, separado por "; ")
        $GroupNames = ""
        if ($null -ne $User.MemberOf) {
            $GroupNames = ($User.MemberOf | ForEach-Object {
                ($_ -split ',')[0] -replace '^CN=', ''
            }) -join "; "
        }

        # Textos auxiliares (mutuamente exclusivos - apenas um "Sim" por linha)
        $InativaTxt       = if ($ApenasInativa)      { "Sim" } else { "Nao" }
        $DesabilitadaTxt  = if ($ApenasDesabilitada) { "Sim" } else { "Nao" }
        $InativaEDesabTxt = if ($InativaEDesab)      { "Sim" } else { "Nao" }

        # Ordem das colunas: identificacao -> status -> dados -> grupos
        $Row = [PSCustomObject]@{
            "UPN"                            = $User.UserPrincipalName
            "SamAccount"                     = $User.SamAccountName
            "Inativa +$DiasInatividade`dias" = $InativaTxt
            "Desabilitada"                   = $DesabilitadaTxt
            "Inativa e Desabilitada"         = $InativaEDesabTxt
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
Write-Log ("Contadores A/B/C/D -> A={0} B={1} C={2} D={3}" -f $CountApenasInativas, $CountApenasDesabilitadas, $CountDesabEInativas, $CountTotalAD)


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

# Textos alinhados com pontinhos
$LinhaA = " * Contas Apenas Inativas ..............:".PadRight(52) + ("{0,4}" -f $CountApenasInativas)
$LinhaB = " * Contas Apenas Desabilitadas .........:".PadRight(52) + ("{0,4}" -f $CountApenasDesabilitadas)
$LinhaC = " * Contas Desabilitadas e Inativas .....:".PadRight(52) + ("{0,4}" -f $CountDesabEInativas)
$LinhaD = " * Total de Contas no AD ...............:".PadRight(52) + ("{0,4}" -f $CountTotalAD)

Write-Host "`n# ------------------------------------------------------------" -ForegroundColor Cyan
Write-Host ("- Nome do Script e versao : {0} - v{1}" -f $ScriptName, $ScriptVersion)
Write-Host "- Data                    : $($EndTime.ToString('dd/MM/yyyy HH:mm:ss'))"
Write-Host "- Hostname executado      : $Hostname"
Write-Host "# ------------------------------------------------------------" -ForegroundColor Cyan
Write-Host "- Login do Usuario        : $CurrentUser"
Write-Host "- Tempo de execucao       : $TimeFormatted"
Write-Host ""
Write-Host "- Nome do Dominio         : $DomainName"
Write-Host "- Periodo de Inatividade  : $DiasInatividade dias"
Write-Host ""
Write-Host "# ------------------------------------------------------------" -ForegroundColor Cyan
Write-Host " SUMARIO DE CONTAS" -ForegroundColor Yellow
Write-Host "# ------------------------------------------------------------" -ForegroundColor Cyan
Write-Host $LinhaA
Write-Host $LinhaB
Write-Host $LinhaC
Write-Host $LinhaD
Write-Host "# ------------------------------------------------------------" -ForegroundColor Cyan
Write-Host " (A + B + C <= D; contas saudaveis = D - (A + B + C))" -ForegroundColor DarkGray
Write-Host ""
Write-Host ("- Diretorio do Script    : {0}" -f $ScriptDir)
Write-Host ("- Diretorio do Dominio   : {0}" -f $ReportDir)
Write-Host ("- CSV de Auditoria       : {0}" -f $CsvPath)
Write-Host ("- LOG de Execucao        : {0}" -f $LogPath)
Write-Host "# ------------------------------------------------------------" -ForegroundColor Cyan
Write-Host "Auditoria finalizada." -ForegroundColor Green
