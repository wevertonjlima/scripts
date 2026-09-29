
# Relatório Gerencial - Script de Auditoria de Contas Inativas e Desabilitadas no Active Directory

**Projeto:** Auditoria de Contas Inativas e Desabilitadas no Active Directory  
**Script:** AUDCID_90dias.ps1  
**Versão Final (GOLD):** 1.4.0  
**Autor:** Weverton Lima `(wevertonjlima@gmail.com)`  
**Data de Congelamento:** 29/09/2026  
**Ambiente de Homologação:** Windows Server 2016 · PowerShell 5.1 · Hyper-V (VM isolada) · Domínio `acme.labs`  
**Script Complementar:** AUDCiDQ.ps1 v1.0.1 (quarentena e rollback)

---

## 1. Motivação

A higiene do Active Directory é um dos pilares fundamentais de segurança em ambientes corporativos. Contas de usuários inativas ou desabilitadas que permanecem no diretório sem tratamento representam riscos concretos:

- **Superfície de ataque ampliada** — credenciais esquecidas podem ser exploradas para acesso não autorizado.
    
- **Conformidade e auditoria** — frameworks como ISO 27001, LGPD e CIS Benchmarks exigem controle de ciclo de vida de identidades.
    
- **Poluição operacional** — relatórios de grupo, permissões e inventário ficam distorcidos com contas zumbis.
    
- **Custo de gestão** — quanto maior o diretório sem curadoria, maior o esforço de administração.
    

O **AUDCID_90dias.ps1** nasceu para atender essa necessidade: produzir, de forma **segura, versionada e auditável**, um relatório das contas que estejam:

1. **Inativas** — sem logon há mais de X dias (configurável, padrão 90).
    
2. **Desabilitadas** — com `userAccountControl` sinalizando conta desativada.
    
3. **Ambas as condições simultaneamente** — categoria combinada.
    

Nenhuma alteração é feita no diretório. O script é **somente leitura** — um instrumento de diagnóstico, não de remediação. A ação sobre as contas identificadas fica a cargo do script complementar, o **AUDCiDQ.ps1** (quarentena e rollback), que consome o CSV gerado por este script.

---

## 2. Detalhes Pensados no Script

### 2.1 Segurança e Postura Operacional

|Item|Decisão|Racional|
|---|---|---|
|**Escopo**|Apenas leitura (`Get-ADUser`, `Get-ADDomain`)|Zero risco de alteração acidental em produção|
|**Confirmação interativa**|Pergunta `S/N` antes de coletar|Evita execução por engano; segue princípio de "least surprise"|
|**Contas de sistema excluídas**|`krbtgt`, `Guest`, `DefaultAccount`, `WDAGUtilityAccount`|São contas nativas que nunca devem entrar em auditoria de inativos|
|**Categoria D — Total no AD**|Conta após exclusões|Garante que `A + B + C ≤ D` sempre faça sentido|

### 2.2 Autonomia e Portabilidade

|Item|Decisão|Racional|
|---|---|---|
|**PowerShell 5.1**|Linguagem alvo|Nativo no Windows Server 2016+, sem dependências externas|
|**Módulo ActiveDirectory nativo**|Sem instalação extra|Roda direto em DCs e em estações com RSAT|
|**Log paralelo em arquivo**|`AUDCID_(dns)_(timestamp).log`|Trilha completa da execução, persistente|
|**Try/catch em pontos críticos**|Domínio, AD, CSV, criação de pasta|Falhas controladas em vez de resultados parciais silenciosos|
|**Recomendação de Modo Administrador**|Aviso no banner|Embora somente leitura, consultas massivas podem exigir privilégios elevados|

#### 2.2.1 Estrutura de Diretórios — Subpasta por Domínio

O AUDCID_90dias adota **estrutura fixa com raiz dinâmica**, alinhada ao script irmão AUDCiDQ:
```
(raiz_dinamica)\(dns_domain)\
├── AUDCID_(dns)_(timestamp).csv
└── AUDCID_(dns)_(timestamp).log
```



**Subpasta por domínio** — `(dns_domain)` (ex: `acme.labs`) é criada automaticamente. Vantagens:

- Organização natural em ambientes multi-domínio
    
- CSV e LOG compartilham timestamp base
    
- Backup e versionamento triviais
    
- Contexto visível na árvore de diretórios
    
- **Simetria total com o AUDCiDQ** — mesmos paths, mesma estrutura, apenas prefixos diferentes (`AUDCID_` vs `AUDCIDQ_`)
    

### 2.3 Modelo de Classificação (A/B/C/D)

A grande evolução conceitual do script foi abandonar a sobreposição de categorias em favor de **três categorias mutuamente exclusivas** e um total:

|Categoria|Descrição|Regra|
|---|---|---|
|**A**|Apenas Inativas|`Inativa = Sim` **e** `Desabilitada = Nao`|
|**B**|Apenas Desabilitadas|`Inativa = Nao` **e** `Desabilitada = Sim`|
|**C**|Desabilitadas e Inativas|`Inativa = Sim` **e** `Desabilitada = Sim`|
|**D**|Total de Contas no AD|Após exclusões de sistema|

**Invariante matemática:** `A + B + C ≤ D`. A diferença `D − (A + B + C)` representa as contas **saudáveis** — ativas e com logon recente.

Essa modelagem resolve uma ambiguidade frequente em auditorias: _"quantas contas estão desabilitadas?"_ — a resposta depende de se contas desabilitadas-e-inativas contam ou não. Aqui, cada conta cai em **exatamente uma** das três categorias.


### 2.4 Período de Inatividade Configurável em Runtime

Após a confirmação `S/N`, o script pergunta ao operador qual o período de inatividade:
```
Informe o periodo de inatividade em dias (Enter = 90):
```

| Entrada                                   | Comportamento                                            |
| ----------------------------------------- | -------------------------------------------------------- |
| **Enter** (vazio)                         | Usa o valor padrão configurado (`$DiasInatividade = 90`) |
| **Número positivo** (ex: `60`)            | Sobrescreve o padrão apenas nesta execução               |
| **Valor inválido** (ex: `abc`, `-5`, `0`) | Avisa e cai para o padrão                                |


### 2.5 Módulo de Saída (Console + CSV + LOG)

O script produz **três artefatos por execução**, todos com o mesmo timestamp base:

1. **Console** — banner, sumário de contagem e caminhos completos dos arquivos
    
2. **CSV** — relatório detalhado linha a linha, com delimitador `;` e codificação UTF-8 BOM (compatível com Excel pt-BR)
    
3. **LOG** — trilha completa da execução (início, parâmetros, contadores, fim, duração)
    

### 2.6 Colunas do CSV

O CSV gerado contém **13 colunas**, na seguinte ordem:

| #   | Coluna                     | Descrição                                                             |
| --- | -------------------------- | --------------------------------------------------------------------- |
| 1   | UPN                        | User Principal Name                                                   |
| 2   | SamAccount                 | Nome de logon pré-Windows 2000                                        |
| 3   | **Inativa +Xdias**         | Sim apenas se for categoria A (mantém o período para rastreabilidade) |
| 4   | **Desabilitada**           | Sim apenas se for categoria B                                         |
| 5   | **Inativa e Desabilitada** | Sim apenas se for categoria C                                         |
| 6   | Full Name                  | Nome completo                                                         |
| 7   | Name                       | Nome                                                                  |
| 8   | Surname                    | Sobrenome                                                             |
| 9   | LastLogonDate              | Data do último logon                                                  |
| 10  | WhenCreated                | Data de criação da conta                                              |
| 11  | Descricao                  | Campo Description                                                     |
| 12  | DistinguishedName          | DN da conta                                                           |
| 13  | Grupos                     | Grupos dos quais a conta é membro                                     |

**Invariante:** cada linha tem **exatamente um `Sim`** entre as colunas 3, 4 e 5 — garantindo que a conta pertence a exatamente uma das categorias A, B ou C.

### 2.7 Alinhamento com o AUDCiDQ

Os dois scripts formam um ecossistema coeso, com paths e padrões idênticos:

|Item|AUDCID_90dias v1.4.0|AUDCiDQ v1.0.1|
|---|---|---|
|Estrutura de pastas|`(ScriptDir)\(dns_domain)\`|`(ScriptDir)\(dns_domain)\`|
|Padrão do CSV|`AUDCID_(dns)_(timestamp).csv`|`AUDCIDQ_(dns)_(timestamp).csv`|
|Padrão do LOG|`AUDCID_(dns)_(timestamp).log`|`AUDCIDQ_(dns)_(timestamp).log`|
|Timestamp|`yyyy-MM-dd--HH-mm`|`yyyy-MM-dd--HH-mm`|
|Sumário com pontinhos|✅|✅|
|Aviso de Modo Administrador|✅ (recomendação)|✅ (obrigatório)|
|Cabeçalho Weverton Lima|✅|✅|
|`$ScriptName`|✅|✅|

---

## 3. Método - Ambiente de Homologação

Para comprovação e teste de eficiência foi criado uma ambiente de homologação com as seguintes características: 

* **Domínio Active Directory** : acme.corp
* **Domain Controller / S.O** : hermes.acme.corp / Windows Server 2016
* **Grupo de Contas Manipuladas** : 9 contas


Lista das contas UPNs e Características Inativas e Desabilitadas:

| UPN                      | Inativa | Desabilitada | LastLogonDate | WhenCreated |
| ------------------------ | ------- | ------------ | ------------- | ----------- |
| Ania.Janeiro@acme.corp   | Sim     | Nao          | 01/01/2026    | 01/01/2026  |
| Brau.Fevereiro@acme.corp | Sim     | Nao          | 01/02/2026    | 01/02/2026  |
| Cass.Marco@acme.corp     | Sim     | Nao          | 01/03/2026    | 01/03/2026  |
| Dick.Abril@acme.corp     | Nao     | Nao          | 29/09/2026    | 01/04/2026  |
| Enio.Maio@acme.corp      | Nao     | Sim          | 29/09/2026    | 01/05/2026  |
| Fabi.Junho@acme.corp     | Nao     | Sim          | 29/09/2026    | 01/06/2026  |
| Guss.Julho@acme.corp     | Nao     | Sim          | 29/09/2026    | 01/07/2026  |
| Hila.Agosto@acme.corp    | Nao     | Sim          | 29/09/2026    | 01/08/2026  |
| Igor.Setembro@acme.corp  | Nao     | Nao          | 29/09/2026    | 01/09/2026  |

[picture_01]

<img width="660" height="335" alt="image" src="https://github.com/user-attachments/assets/04e8a993-d16c-4bcc-b868-0f0c9640aa37" />



## 4. Como Usar

### 4.1 Pré-requisitos

- Windows Server 2016 ou superior (ou estação com RSAT instalado)
    
- PowerShell 5.1
    
- Módulo `ActiveDirectory` disponível
    
- Conta com privilégios de **Domain Admin**
    
- Sessão com acesso a um **Controlador de Domínio**
    
- **Recomendado:** PowerShell executado como Administrador
    

### 4.2 Passo a passo

**4.2.1. Salve o script** em uma pasta de sua escolha. Exemplo:
[prompt]
```
C:\Temp\AUDCID_90dias\AUDCID_90dias.ps1
```

**4.2.2. Abra o PowerShell** e navegue até a pasta:
[powershell]
```
CD C:\Temp\AUDCID_90dias
```

**4.2.3. Execute o script:**
[powershell]
```
.\AUDCID_90dias.ps1
```

[picture_02]

<img width="841" height="392" alt="image" src="https://github.com/user-attachments/assets/eea07356-b1f2-4d13-bd09-70c60c5e4ddf" />



**4.2.4. Interaja com o script:**

| Etapa       | Ação esperada                                                     |
| ----------- | ----------------------------------------------------------------- |
| Banner      | Leitura dos metadados (versão, diretório, avisos)                 |
| Confirmação | Digite `S` e pressione Enter                                      |
| Período     | Pressione Enter para 90 dias **ou** digite outro valor (ex: `60`) |
| Coleta      | Aguarde a mensagem `[*] Coletando dados...`                       |
| Sumário     | Visualize o resumo A/B/C/D e os caminhos completos dos arquivos   |

[picture_03]

<img width="1026" height="675" alt="image" src="https://github.com/user-attachments/assets/2f1ebc28-5045-4fb6-93c8-854103c99c47" />



**4.2.5. Localize os arquivos gerados:**

```
C:\Temp\AUDCID_90dias\acme.labs\
├── AUDCID_acme.labs_2026-09-29--03-34.csv
└── AUDCID_acme.labs_2026-09-29--03-34.log
```


[picture_04]

<img width="993" height="503" alt="image" src="https://github.com/user-attachments/assets/094346be-7b4f-4bbf-983d-63a12e658512" />




### 4.3 Boas práticas

- **Agende execuções periódicas** (mensal ou trimestral) via Task Scheduler, salvando os CSVs em repositório versionado.
    
- **Não edite a versão GOLD** — qualquer necessidade nova vira uma versão superior em arquivo separado.
    
- **Consuma o CSV com o AUDCiDQ** — o CSV gerado é a entrada natural do modo `-q` do script de quarentena.
    
- **Use o LOG** como evidência de auditoria — ele registra quem rodou, quando, com qual parâmetro e qual o resultado.
    

---

## 5. Resultados Obtidos

Os resultados abaixo foram extraídos da homologação em ambiente controlado (`acme.labs`, 8 contas no AD, incluindo contas sintéticas com datas retroativas para validar cada categoria).

### 5.1 Sumário Console

[picture_05]

<img width="1017" height="672" alt="image" src="https://github.com/user-attachments/assets/afb4f2f0-6f76-4a33-93b1-6d1ba5c1c2cf" />


**Leitura:**

|Categoria|Quantidade|Interpretação|
|---|---|---|
|**A**|4|Contas com logon antigo, ainda habilitadas|
|**B**|1|Conta desabilitada com logon recente|
|**C**|1|Conta desabilitada **e** inativa|
|**D**|8|Total de contas úteis no AD|
|**Saudáveis**|2|`D − (A + B + C) = 8 − 6 = 2` contas ativas com logon recente|

### 5.2 Arquivo CSV

Layout gerado:
[picture_06]

<img width="1116" height="272" alt="image" src="https://github.com/user-attachments/assets/d84dc7da-41f3-46fe-b1c7-2438ac5302b1" />



### 5.3 Validações Executadas

| Cenário testado                                            | Resultado |
| ---------------------------------------------------------- | --------- |
| Execução com Enter (padrão 90 dias)                        | ✅         |
| Execução com valor customizado (45 dias)                   | ✅         |
| Execução com valor inválido (`abc`) — fallback para 90     | ✅         |
| Conta apenas inativa (categoria A)                         | ✅         |
| Conta apenas desabilitada (categoria B)                    | ✅         |
| Conta desabilitada **e** inativa (categoria C)             | ✅         |
| Coerência `A + B + C ≤ D`                                  | ✅         |
| Contas de sistema (`krbtgt`, `Guest`) excluídas            | ✅         |
| CSV com delimitador `;` e UTF-8 BOM (Excel pt-BR)          | ✅         |
| **Nome dos arquivos no padrão `AUDCID_(dns)_(timestamp)`** | ✅         |
| **Timestamp no formato `yyyy-MM-dd--HH-mm`**               | ✅         |
| **Sumário final com caminhos completos**                   | ✅         |
| **Aviso de Modo Administrador no banner**                  | ✅         |
| **Estrutura de pastas alinhada ao AUDCiDQ**                | ✅         |

---

## 6. Considerações Finais

O **AUDCID_90dias.ps1 v1.4.0** representa a consolidação de um processo de engenharia iterativo e bem-sucedido. Partindo de um requisito simples — _"listar contas inativas há 90 dias"_ — o script evoluiu para uma ferramenta de auditoria robusta, com:

- **Modelagem de domínio clara** (A/B/C/D mutuamente exclusivos)
    
- **UX interativa** (período configurável em runtime, com padrão sensato)
    
- **Rastreabilidade completa** (log, CSV e console consistentes)
    
- **Portabilidade real** (raiz dinâmica, estrutura fixa, zero hardcoded paths)
    
- **Postura segura** (somente leitura, confirmação explícita, exclusões justificadas)
    
- **Alinhamento cross-script** (paths, nomes e timestamp idênticos ao AUDCiDQ)
    

### 6.1 Ecossistema AUDCID / AUDCiDQ

Os dois scripts formam uma dupla coesa para o ciclo de higiene do Active Directory:

| Script                | Papel                                                                   | Altera o AD? |
| --------------------- | ----------------------------------------------------------------------- | ------------ |
| **AUDCID_90dias.ps1** | **Diagnostica** — <br>gera o relatório de contas inativas/desabilitadas | ❌ Não        |
| **AUDCiDQ.ps1**       | **Age** — <br>move para quarentena ou restaura ao local de origem       | ✅ Sim        |


### 6.2 Fluxo Operacional :

Recomenda-se o seguinte fluco de ações para manter a sanitização do ambiente.

1. AUDCID_90dias.ps1  →  gera o CSV de auditoria
2. Admin edita o CSV  →  define o escopo aprovado pela OL
3. AUDCiDQ.ps1 -q     →  move as contas para a quarentena
4. AUDCiDQ.ps1 -r     →  (se necessário) restaura as contas ao local de origem

---

## 7. Script - AUDCiD_90dias.ps1

------------------------------------------------------------------

 AUDCiD - Script de Auditoria de Contas Inativas e Desabilitadas no Active Directory.

```
# Start-Of-Script


# End-Of-Script

```
 ------------------------------------------------------------------------
 
 
