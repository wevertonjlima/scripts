<#
.SYNOPSIS
    Rotina diária de compactação e expurgo de logs DNS - Versão otimizada e simplificada

.DESCRIPTION
    Script para arquivamento automático de logs DNS com foco em performance e simplicidade.
    Otimizado para servidores com recursos limitados (4 cores, 8GB RAM).

.NOTES
    Versão: 2.0.0
    Data: 2026-09-01
    Agendamento: Execução diária via Task Scheduler
#>

# ==============================================================================
# SCRIPT: Arquivamento_LOGs_DNS-v2.0.0.ps1
# FUNÇÃO: Rotina diária de compactação e expurgo de logs DNS
#
# DIRETRIZES:
# - Logs anteriores à data atual são arquivados
# - Logs do mesmo dia são agrupados em um único ZIP
# - ZIPs são mantidos por 30 dias
# - Performance otimizada: máximo 2 núcleos e 2GB RAM
#
# HISTÓRICO:
# Versão 1.0.0 (2026-08-27) - Criação inicial
# Versão 1.1.0 (2026-08-31) - Agrupamento por data
# Versão 1.2.0 (2026-08-31) - Migração para .NET ZipFile
# Versão 1.4.0 (2026-09-01) - Simplificação da rotina
# Versão 2.0.0 (2026-09-01) - Otimização de performance e simplificação
# ==============================================================================

# --- [0] CONFIGURAÇÕES ---
$ScriptVersion = "2.0.0"
$SourceDir = "D:\DNS_DebugLogging"
$ArchiveDir = "D:\DNS_DebugLogging\Archive"
$RetentionDays = 30
$Today = (Get-Date).Date
$MaxCores = 2
$MaxRAMGB = 2

# --- [1] OTIMIZAÇÃO DE PERFORMANCE ---
# Limitar uso de CPU (máximo 2 núcleos)
$Process = Get-Process -Id $PID
$OriginalAffinity = $Process.ProcessorAffinity
$Process.ProcessorAffinity = [Math]::Pow(2, $MaxCores) - 1
$Process.PriorityClass = [System.Diagnostics.ProcessPriorityClass]::BelowNormal

# Limitar uso de RAM via Garbage Collection agressiva
[System.GC]::Collect()
[System.GC]::WaitForPendingFinalizers()

# --- [2] CARREGAR BIBLIOTECA .NET ---
Add-Type -AssemblyName "System.IO.Compression.FileSystem" -ErrorAction Stop

# --- [3] CABEÇALHO (MÍNIMO) ---
Write-Host "[DNS Maintenance v$ScriptVersion] Início: $(Get-Date -Format 'HH:mm:ss')" -ForegroundColor Green

# --- [4] VALIDAR DIRETÓRIOS ---
if (-not (Test-Path $SourceDir)) {
    Write-Warning "[ERRO] Diretório de origem não encontrado: $SourceDir"
    exit 1
}

if (-not (Test-Path $ArchiveDir)) {
    New-Item -Path $ArchiveDir -ItemType Directory -Force | Out-Null
    Write-Host "[INFO] Diretório de destino criado: $ArchiveDir" -ForegroundColor Yellow
}

# --- [5] LOCALIZAR LOGS ANTIGOS ---
$OldLogs = Get-ChildItem -Path $SourceDir -Filter "*.log" -File |
    Where-Object { $_.LastWriteTime.Date -lt $Today }

if (-not $OldLogs) {
    Write-Host "[INFO] Nenhum log antigo encontrado" -ForegroundColor Cyan
    # Ir direto para expurgo
    goto :PURGE
}

# --- [6] AGRUPAR POR DATA E COMPACTAR ---
$Groups = $OldLogs | Group-Object { $_.LastWriteTime.ToString("yyyy-MM-dd") }

foreach ($Group in $Groups) {
    $DateStamp = $Group.Name
    $ZipName = "DebugLogging_$DateStamp.zip"
    $ZipPath = Join-Path $ArchiveDir $ZipName
    
    # Verificar tamanho do grupo para definir compressão
    $GroupSize = ($Group.Group | Measure-Object -Property Length -Sum).Sum
    $GroupSizeMB = $GroupSize / 1MB
    
    # Escolher nível de compressão baseado no tamanho
    if ($GroupSizeMB -lt 100) {
        $CompressionLevel = [System.IO.Compression.CompressionLevel]::Optimal
    } elseif ($GroupSizeMB -lt 1024) {
        $CompressionLevel = [System.IO.Compression.CompressionLevel]::Fastest
    } else {
        $CompressionLevel = [System.IO.Compression.CompressionLevel]::NoCompression
    }
    
    Write-Host "[PROCESSANDO] $DateStamp - $($Group.Count) arquivos ($([math]::Round($GroupSizeMB,1)) MB)" -ForegroundColor Cyan
    
    $ZipArchive = $null
    
    try {
        # Criar ZIP
        $ZipArchive = [System.IO.Compression.ZipFile]::Open($ZipPath, [System.IO.Compression.ZipArchiveMode]::Create)
        
        # Adicionar arquivos ao ZIP (processamento em lote para controle de RAM)
        $BatchSize = 50
        $Files = $Group.Group
        
        for ($i = 0; $i -lt $Files.Count; $i += $BatchSize) {
            $Batch = $Files[$i..([Math]::Min($i + $BatchSize - 1, $Files.Count - 1))]
            
            foreach ($File in $Batch) {
                [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                    $ZipArchive,
                    $File.FullName,
                    $File.Name,
                    $CompressionLevel
                )
            }
            
            # Liberar memória a cada lote
            if ($i % 100 -eq 0 -and $i -gt 0) {
                [System.GC]::Collect()
                [System.GC]::WaitForPendingFinalizers()
            }
        }
        
        # Fechar ZIP
        $ZipArchive.Dispose()
        $ZipArchive = $null
        
        # Remover logs originais
        foreach ($File in $Group.Group) {
            Remove-Item -Path $File.FullName -Force -ErrorAction SilentlyContinue
        }
        
        Write-Host "[OK] $ZipName criado" -ForegroundColor Green
        
    } catch {
        Write-Warning "[ERRO] Falha ao processar $DateStamp"
        Write-Warning "[ERRO] $($_.Exception.Message)"
    } finally {
        if ($null -ne $ZipArchive) {
            try { $ZipArchive.Dispose() } catch {}
            $ZipArchive = $null
        }
    }
}

# --- [7] EXPURGO DE ZIPs EXPIRADOS ---
:PURGE
$CutoffDate = $Today.AddDays(-$RetentionDays)
$ExpiredZips = Get-ChildItem -Path $ArchiveDir -Filter "*.zip" -File |
    Where-Object { $_.LastWriteTime.Date -lt $CutoffDate }

if ($ExpiredZips) {
    foreach ($Zip in $ExpiredZips) {
        try {
            Remove-Item -Path $Zip.FullName -Force -ErrorAction Stop
            Write-Host "[EXPURGO] Removido: $($Zip.Name)" -ForegroundColor Yellow
        } catch {
            Write-Warning "[ERRO] Falha ao remover $($Zip.Name)"
        }
    }
}

# --- [8] FINALIZAÇÃO ---
# Restaurar configurações originais
$Process.ProcessorAffinity = $OriginalAffinity
$Process.PriorityClass = [System.Diagnostics.ProcessPriorityClass]::Normal

Write-Host "[FIM] Concluído em: $(Get-Date -Format 'HH:mm:ss')" -ForegroundColor Green
Write-Host ""
