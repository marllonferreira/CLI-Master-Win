# Manual Completo de Funções — CLI Master Win

Este documento detalha todas as funcionalidades disponíveis nas **6 abas principais** do [CLI-Master-Win.ps1](CLI-Master-Win.ps1) (`v2.5.0`), servindo como guia de referência técnica para uso em bancada e criação de novos perfis modulares.

---

## Visão Geral da Interface e Arquitetura
- **Janela Principal (`920 x 744`)**: Interface WinForms nativa com borda contínua adaptável ao tema, cabeçalho com detecção de Sistema Operacional/Build/Arquitetura/Fabricante/Modelo, badge de privilégio (`Administrador [OK]`) e seletor de tema (**Automático**, **Escuro** e **Claro** calibrado para alto contraste com bordas de `1px` em abas, sub-abas e cards).
- **Modos de Execução**:
  - **Local**: Detecta `$PSCommandPath` e consome recursos locais (`scripts\`, `apps\`, `libs\`, `tools\`).
  - **Remoto (`irm ... | iex`)**: Exibe janela de carregamento adaptada ao tema ativo, carrega DLLs em memória via NuGet (com limpeza automática de temporários) e busca perfis `.ps1`, listas de apps e utilitários portáteis diretamente do repositório GitHub.
- **Encerramento Limpo**: Ao fechar a janela principal (ou cancelar operações), verifica primeiro se há `%TEMP%\CLI-Master-Win-error.log` não visto (exibindo o modal temático `Show-ErrorLogPromptModal` com **Ver Log** e **Fechar e Limpar**), restaura automaticamente políticas do Windows Update, encerra sensores ativos (`LibreHardwareMonitorLib`), workers de estresse, o `ToolTip` global (`$script:GuiToolTip`), relatório HTML temporário de bateria (`CLI-Master-BatteryReport.html`), o próprio log temporário (`CLI-Master-Win-error.log`) e processos/pastas temporárias de ferramentas portáteis (`CPU-Z`, `GPU-Z` e `CrystalDiskInfo`). O script temporário de otimização (`CLI-Master-Win-Otimizacao.ps1`) também se auto-remove ao final da execução.
- **Codificação**: `CLI-Master-Win.ps1` é mantido em **100% ASCII puro sem BOM** (acentos via `$([char]0xXXXX)` / `\uXXXX`) para garantir compatibilidade idêntica no Modo Local e no Modo Remoto via `irm ... | iex` (ver [REGRAS_PROJETO.md](REGRAS_PROJETO.md)).

---

## 1. Aba **Drivers** (3 Sub-Abas: Backup | Restaurar | Drivers Online)

A gestão de drivers é unificada em uma única aba principal dividida em **3 sub-abas**:

### Sub-Aba 1: **Backup**
- **Carregamento Sob Demanda e Assíncrono**: Botão **Carregar Lista de Drivers** que consulta os drivers de terceiros instalados no Windows via `Get-WindowsDriver -Online` usando Runspace em segundo plano (sem travar a interface).
- **Filtro e Seleção**: Marca automaticamente os drivers de terceiros por padrão e permite filtrar por categoria (`Vídeo`, `Rede`, `Áudio`, `Bluetooth`, `Outros`), com botões **Marcar Todos** e **Desmarcar Todos** respeitando o filtro ativo.
- **Destino e Opções na Mesma Linha**: Perfis de nome de pasta (`Detectar automaticamente`, `Windows 11`, `Windows 10`, `Personalizado...`), detecção automática de unidades (priorizando unidades diferentes de `C:\`) e checkboxes integrados na mesma linha do botão **Iniciar Backup** (*Abrir pasta ao concluir* e *Alertar backup na unidade C:*).
- **Exportação Legível**: Proteção contra sobrescrita (*Atualizar/Sobrescrever*, *Criar nova pasta numerada `_2`* ou *Cancelar*), exportação direta para pastas legíveis (`<Categoria>_<Fabricante>_<Driver>`) e geração de `info-backup.txt` com atalhos para **Abrir Pasta** e **Ver Informações**.

### Sub-Aba 2: **Restaurar**
- **Validação por `info-backup.txt` e Alerta de Hardware**: Aceita tanto a pasta raiz quanto a subpasta única imediata contendo `info-backup.txt` (orientando a selecionar a subpasta caso haja múltiplos backups). Compara **Marca** e **Modelo** registrados no backup com o computador atual e exibe alerta de confirmação (**Hardware Diferente**) caso pertença a outro equipamento.
- **Restauração Silenciosa em Lote ou Individual**: Filtro por categoria, seleção individual com destaque visual dinâmico no botão **Restaurar Selecionados**, e execução assíncrona via `pnputil.exe` em Runspace com barra de progresso e log detalhado para **Restaurar Tudo** ou **Restaurar Selecionados**.

### Sub-Aba 3: **Drivers Online** (Windows Update Controlado)
- **Verificação Prévia de Conectividade**: Executa checagem HTTP rápida (`Test-InternetConnectionFast`, timeout de `3s`) ao abrir a sub-aba; caso esteja offline, exibe tela informativa orientando a instalar primeiro o driver de rede pela sub-aba **Restaurar** (com botão **Verificar Novamente**).
- **Blindagem e Restauração Automática do Windows Update**:
  - Salva o estado original do serviço `wuauserv`, das políticas `AU` (`NoAutoUpdate`, `AUOptions`), de bloqueios externos (`DisableWindowsUpdateAccess`) e das chaves de pausa oficial (incluindo a pausa de 20 anos até 2046).
  - Aplica temporariamente `AUOptions = 2` (*Apenas Notificar*), impedindo que o Windows baixe ou instale atualizações cumulativas ou apps sozinho durante o processo.
  - Restaura 100% das configurações originais ao concluir a busca, ao finalizar a instalação ou caso a janela principal seja fechada.
- **Deduplicação Inteligente**: Consulta `Microsoft.Update.Session` (`IsInstalled=0 and Type='Driver'`) e agrupa por `HardwareID`/dispositivo, mantendo visível apenas a versão mais recente e ocultando pacotes antigos duplicados.
- **Instalação Driver por Driver e Exportação**:
  - Baixa e instala um pacote por vez em Runspace, atualizando a barra de progresso proporcionalmente e exibindo no console cada etapa (`Baixando X` -> `Instalando X` -> status), além de alertar sem reiniciar sozinho quando algum driver exigir reinicialização (`RebootRequired`).
  - Botões **Exportar Lista** (salva `.txt` com todos os drivers encontrados, metadados e Hardware IDs) e **Exportar Log** (salva `.txt` com o relatório completo da instalação e auditoria final).

---
## 2. Aba **Scripts** (Perfis Modulares `.ps1` com Seleção Múltipla + Debloat + MAS)
*(Anteriormente chamada **Otimização**.)*

> [!NOTE]
> Controles de **Atalhos Rápidos**, **Windows Update**, **Windows Defender**, **Ponto de Restauração**, **Boot/BIOS/WinRE**, **Impressão/Spooler**, **Contas de Usuários Locais**, **Plano de Energia**, **Limpeza Profunda/WinSxS**, **Manutenção/Reparo (SFC/DISM)**, **UAC**, **Hibernação/FastBoot** e **Licença/Chaves do Windows** ficam dedicados na **[4. Aba Sistema](#4-aba-sistema)**.

### Arquitetura Modular de Perfis (`scripts/*.ps1`)
A aba Otimização lê dinamicamente os arquivos `.ps1` da pasta **`scripts/`**:
- **Modo Local**: Lê diretamente `scripts\*.ps1` na pasta da ferramenta.
- **Modo Remoto**: Consulta a API do GitHub (`repos/marllonferreira/CLI-Master-Win/contents/scripts`) e baixa os perfis `.ps1` disponíveis.
- **Metadados no Cabeçalho**: As primeiras 15 linhas de cada `.ps1` são analisadas para extrair `# Titulo:` e `# Desc:` (ou `# Descrição:`). Caso omitidos, usa o nome do arquivo como fallback:

        # Titulo: Exemplo de Perfil de Bancada
        # Desc: Descrição amigável exibida no painel de detalhes da interface.

### Arquitetura Modular de Remoção de Apps (`apps/*.ps1`)
As duas listas de remoção de aplicativos são carregadas dinamicamente a partir da pasta **`apps/`** (localmente ou via GitHub no Modo Remoto):
- **`apps/microsoft-apps.ps1`**: Lista de aplicativos nativos da Microsoft.
- **`apps/terceiros-apps.ps1`**: Lista de aplicativos de terceiros e bloatwares OEM.
- **Compatibilidade Direta com WinScript**: Basta colar o script exportado do WinScript dentro desses arquivos; o parser extrai automaticamente todos os padrões (`$debloatIds` ou `$packages`) e formata nomes amigáveis na janela **Escolher Apps...**.

### Controles da Interface (Aba 2)
1. **Barra Superior**:
   - **Buscar**: Filtra perfis em tempo real por título, nome do arquivo `.ps1` ou descrição.
   - **Limpar Seleção**: Desmarca todos os perfis marcados, limpa a seleção de visualização e limpa a busca (útil quando você deseja rodar apenas o Debloat de Apps ou o MAS).
   - **Atualizar Lista**: Recarrega os perfis da pasta local ou do GitHub com aviso visual de carregamento.
   - **Indicador de Origem**: Exibe `Local (scripts)` ou `Remoto (GitHub)` com a contagem de perfis encontrados.
2. **Lista Paginada à Esquerda & Painel de Detalhes à Direita (Layout Lado a Lado)**:
   - **À esquerda**: Exibe **8 perfis por página** com navegação `< Anterior` / `Próxima >`, **checkbox individual** em cada linha para marcar múltiplos scripts (inclusive entre páginas diferentes) e contador em tempo real (`X perfil(is) encontrado(s) | Y marcado(s)`).
   - **À direita**: Card dedicado **Detalhes do Perfil** exibindo o título completo, o nome do arquivo `.ps1`, a descrição ampla e o botão **Ver Código do Script...** fixo na base (abre uma janela modal redimensionável com o código-fonte completo e botão **Copiar Código**).
3. **Opções Inferiores, Limpeza Automática & Ordem de Execução**:
   - **Criar ponto de restauração antes de executar**: Desmarcado por padrão; quando marcado, cria um único ponto de restauração (`CLI-Master-Win-Otimizacao`) antes de iniciar qualquer ação, ignorando a trava de 24h do Windows.
   - **Remover Apps Nativos Microsoft**: Checkbox + botão `Escolher Apps...` para seleção individual (`47` pacotes).
   - **Remover Apps de Terceiros / OEM**: Checkbox + botão `Escolher Apps...` para seleção individual (`27` pacotes).
   - **Executar MAS (Ativação Win/Office)**: Executa `irm https://get.activated.win | iex` **sempre após** os perfis `.ps1` e a remoção de apps.
   - **Reiniciar Windows Explorer ao finalizar**: Desmarcado por padrão; quando marcado, reinicia o `explorer.exe` como última etapa antes do resumo final.
   - **Limpeza Automática de Scripts (`.ps1`) e Janela Ajustada**: Ao gerar `%TEMP%\CLI-Master-Win-Otimizacao.ps1`, o motor filtra automaticamente blocos internos conflitantes dos scripts exportados do WinScript (pontos de restauração duplicados, funções auxiliares repetidas e comandos de reinício prematuro do Explorer nos formatos antigo e novo) e abre a janela do PowerShell centralizada ocupando toda a altura útil da tela (do topo até acima da barra de tarefas), com histórico de `3.000` linhas e `Pause` ao final.

### Funções Auxiliares Embutidas (Disponíveis para os Perfis `.ps1`)
Todo script `.ps1` executado pela aba Otimização já tem acesso nativo às seguintes funções:
- `Remove-Packages -Packages <string[]> [-IncludeProvisioned]`: Remove pacotes AppX de todos os usuários e provisionados.
- `Set-AdapterDns -Name <string> -Primary <string> -Secondary <string>`: Configura DNS IPv4 nos adaptadores físicos ativos.
- `Set-PowerPlan -Name <string> -Guid <string>`: Duplica (se necessário) e ativa um plano de energia pelo GUID.
- `Set-RegValue -Path <string> -Name <string> -Value <object> [-Type <REG_DWORD|REG_SZ|...>]`: Cria/altera chaves no Registro via `reg add`.
- `Set-ServiceStartup -Name <string[]> -Type <Automatic|Manual|Disabled> [-Stop]`: Altera o tipo de inicialização e opcionalmente para serviços.
- `Set-TaskState -Name <string[]> -Action <Enable|Disable|Remove>`: Gerencia tarefas agendadas no Agendador de Tarefas.

---

## 3. Aba **Downloads** (Catálogo Modular `apps/downloads.txt` + Lazy Loading)
Aba dedicada a links web e instaladores diretos de bancada (navegadores offline, utilitários, runtimes, diagnóstico, drivers, etc.) lidos do arquivo **`apps/downloads.txt`**:
- **Carregamento Sob Demanda e Cache**: Não realiza checagem de rede nem download de catálogo ao abrir o programa. Executa `Test-InternetConnectionFast` (timeout de `3s`) e `Get-DownloadsCatalog` apenas na primeira abertura da aba, mantendo os dados em cache na sessão (preservado mesmo ao alternar entre tema Claro e Escuro).
- **Modo Local / Remoto**: No Modo Local lê `apps\downloads.txt` diretamente do disco; no Modo Remoto faz **1 única requisição HTTP direta** a `raw.githubusercontent.com/marllonferreira/CLI-Master-Win/main/apps/downloads.txt`.
- **Estado Offline**: Sem conexão ativa, exibe tela informativa orientando a conectar o equipamento à rede, com botão **Verificar Novamente**.
- **Estado Online**: Barra superior com **Buscar**, filtro por **Categoria** (`New-StyledComboBox`), **Limpar**, **Atualizar Lista** e indicador de origem (`Local (apps)` / `Remoto (GitHub)`); lista paginada à esquerda (`10` itens/página com badge de categoria); painel de detalhes à direita com **Copiar Link**; e botão principal **Abrir Link** no rodapé (validando `^https?://`).
- **Formato de `apps/downloads.txt`**: Blocos separados por `---` com `# Titulo:`, `# Categoria:` (opcional, padrão `Geral`), `# Desc:` (ou `# Descricao:`) e `# Url:`.

---

## 4. Aba **Interface** (Até 15 ajustes reversíveis em grade 3×5)
Grade compacta de **3 colunas × 5 linhas** (**15 itens** na Página 1 no Windows 11 e **10 itens** no Windows 10, com paginação dinâmica preparada para futuras expansões) que filtra automaticamente recursos exclusivos do Windows 11 (`Build >= 22000`) quando executado no Windows 10. Cada card exibe título curto (`ShortName`), status colorido e botão direto, com a **descrição completa no `ToolTip`** ao passar o mouse (além dos botões globais **Reiniciar Explorer** e **Atualizar Status**):

| ID | Recurso | Compatibilidade | O que faz | Estados |
| :--- | :--- | :--- | :--- | :--- |
| `darkmode` | **Modo Escuro (Apps e Sistema)** | Win 10 / 11 | Alterna entre o tema escuro e o tema claro para aplicativos e barra de tarefas. | `Escuro` / `Claro` |
| `classicmenu` | **Menu de Contexto Clássico (Windows 10)** | Win 11 | Alterna entre o menu completo clássico e o menu moderno reduzido. | `Clássico (Win10)` / `Padrão (Win11)` |
| `photoviewer` | **Visualizador de Fotos Clássico** | Win 10 / 11 | Habilita o Visualizador de Fotos clássico do Windows na lista 'Abrir com' e associações de arquivo (via `PhotoViewer.dll` e `SupportedTypes`). | `Ativo` / `Padrão` |
| `filextensions` | **Mostrar Extensões de Arquivos** | Win 10 / 11 | Exibe extensões conhecidas (`.exe`, `.pdf`, `.jpg`, `.txt`) no Explorador de Arquivos. | `Visíveis` / `Ocultas` |
| `endtask` | **Botão 'Finalizar Tarefa' na Barra** | Win 11 | Adiciona 'Finalizar Tarefa' ao clicar com o botão direito em apps na barra de tarefas. | `Ativo` / `Padrão` |
| `hiddenfiles` | **Mostrar Arquivos e Pastas Ocultas** | Win 10 / 11 | Exibe arquivos e pastas ocultas (como `AppData` e `ProgramData`) no Explorer. | `Visíveis` / `Ocultos` |
| `taskbarleft` | **Barra de Tarefas à Esquerda (Win11)** | Win 11 | Alinha os ícones da barra de tarefas à esquerda (estilo Windows 10) ou ao centro. | `Esquerda` / `Centro` |
| `recentapps` | **Ocultar Apps Recentes no Iniciar** | Win 11 | Remove a seção 'Adicionados recentemente' no Menu Iniciar. | `Ocultos` / `Visíveis` |
| `settingshome` | **Ocultar Página Inicial das Configurações** | Win 11 | Remove a aba 'Início' (com recomendações) das Configurações do Windows 11. | `Oculta` / `Visível` |
| `desktopicons` | **Ícones na Área de Trabalho (Este Computador e Usuário)** | Win 10 / 11 | Exibe ou oculta os ícones clássicos 'Este Computador' e 'Pasta do Usuário' na Área de Trabalho. | `Visíveis` / `Ocultos` |
| `hidesearch` | **Ocultar Pesquisa na Barra de Tarefas** | Win 10 / 11 | Oculta a caixa ou ícone de pesquisa na barra de tarefas para liberar espaço. | `Oculta` / `Visível` |
| `hidetaskview` | **Ocultar Botão 'Visão de Tarefas' na Barra** | Win 10 / 11 | Remove o ícone de múltiplas áreas de trabalho da barra de tarefas. | `Oculto` / `Visível` |
| `homegallery` | **Remover Início e Galeria do Explorer** *(Win 11)* / **Abrir Explorer em 'Este Computador' (Sem Recentes)** *(Win 10)* | Win 10 / 11 | Oculta Início/Galeria (Win 11) ou arquivos/pastas recentes (Win 10) e abre direto em 'Este Computador'. | `Ativo` / `Padrão` |
| `hidewidgets` | **Ocultar Widgets / Notícias** | Win 10 / 11 | Oculta o botão de Widgets (Win 11) ou Notícias e Interesses (Win 10) na barra de tarefas. | `Ocultos` / `Visíveis` |
| `itemcheckboxes` | **Caixas de Seleção no Explorer** | Win 10 / 11 | Exibe ou oculta as caixas de seleção ao passar o mouse sobre arquivos e pastas no Explorer. | `Visíveis` / `Ocultas` |

---
## 4. Aba **Sistema** (Layout Híbrido em 2 Páginas — 15 Cards — Win 10 / Win 11)
Painel unificado distribuído em **2 páginas** (`< Anterior` / `Próxima >`) com `ToolTip` explicativo em todos os botões, status em negrito de alto contraste e botão global **Atualizar Status do Sistema**:

### Página 1 — Acesso Rápido de Bancada (9 Cards)
1. **Atalhos Rápidos de Manutenção** (`2 × 5` — 10 botões): **Serviços** (`services.msc`), **Painel de Controle** (`control.exe`), **Dispositivos** (`devmgmt.msc`), **Pasta Temp** (`%TEMP%`), **Editor de Registro** (`regedit.exe`), **Programas** (`appwiz.cpl` — Programas e Recursos), **Gerenc. de Disco** (`diskmgmt.msc`), **Agendador Tarefas** (`taskschd.msc`), **Config. do Sistema** (`msconfig.exe`) e **Conexões de Rede** (`ncpa.cpl`).
2. **Política do Windows Update**: Exibe o status real do serviço `wuauserv` e permite alternar entre **Padrão (Ativo)**, **Pausar 20a** (pausa oficial até 2046) e **Abrir Update** (`ms-settings:windowsupdate`).
3. **Windows Defender**: Exibe status real de **Tempo Real**, **Tamper Protection** e **CPU Scan (%)** (verde/âmbar, ou `Inativo | CPU Scan: Indisponível` se `WinDefend` estiver parado), com botões **Abrir Defender** (`windowsdefender://threatsettings`) e alternância **Limitar p/ 25% / Alternar p/ 50%**.
4. **Ponto de Restauração**: Exibe o nome e a data/hora do último ponto criado no Windows (`Get-ComputerRestorePoint`), com botão **Criar Ponto** (abre o modal temático `Show-CreateRestorePointModal` para definir um nome personalizado sem a trava de 24 horas) e botão **Restaurar / Proteção** (`SystemPropertiesProtection.exe`).
5. **Boot e Recuperação**: Detecta o modo de firmware (**`UEFI`** ou **`Legacy`**) e o status do **`Secure Boot`** (`Confirm-SecureBootUEFI`), oferecendo botões com confirmação para **Reiniciar p/ BIOS** (`shutdown /r /fw /t 0`) e **Opções Avanç. WinRE** (`shutdown /r /o /t 0`).
6. **Impressão e Spooler**: Monitora o estado do serviço `Spooler` e a quantidade de arquivos presos na fila (`System32\spool\PRINTERS`), com botões **Ligar / Deslig.**, **Reiniciar** e **Limpar Fila** (para o serviço, limpa documentos travados e religa o Spooler em 1 clique).
7. **Contas e Usuários Locais**: Exibe o contador **`Contas Ativas`** e separa criação e edição em **2 modais temáticos dedicados**:
   - **Criar Usuário** (`Show-CreateLocalUserModal`): cria conta local com ou sem senha e define a permissão (*Administrador* ou *Usuário Padrão*).
   - **Gerenciar Usuários** (`Show-ManageLocalUsersModal`): lista contas locais com perfil, status de ativação e detecção de senha, oferecendo **Alternar Admin / Padrão**, **Ativar / Desativar**, **Alterar / Limpar Senha** e **Excluir** (com proteção automática contra alteração/exclusão da conta logada) e `ToolTips` explicativos.
8. **Manutenção e Reparo**: **Limpar Temp** (`%TEMP%`, `C:\Windows\Temp` e cache do Windows Update), **SFC Scannow** e **DISM Repair** (em nova janela dedicada do PowerShell).
9. **Diagnóstico de Tela Azul (BSOD)**: Lê nativamente o histórico de `WER-SystemErrorReporting (ID 1001)`, `Kernel-Power (ID 41)` e a contagem de arquivos em `C:\Windows\Minidump`. Exibe o status no card (`0 erro(s)` ou quantidade e data do último evento) e abre o modal dedicado **`Show-BsodViewerModal`** com filtro (`Todos`, `Apenas Telas Azuis`, `Apenas Deslig. Inesperado`), dicionário interno com **33 códigos BSOD em PT-BR** (resumo, causa provável, o que testar primeiro, parâmetros `P1–P4` e status do `.dmp`), aviso claro para códigos fora do mapeamento, botões **`Abrir Minidump`**, **`Copiar Erro`**, **`Pesquisar na Web`** e **`Exportar (.txt)`**.

### Página 2 — Ferramentas Complementares (6 Cards)
10. **Limpeza Profunda e Disco**: Exibe o espaço livre e total da unidade do sistema (`C:`) e oferece **Limpeza de Disco** (`cleanmgr.exe`) e **Limpar WinSxS** (`DISM /Online /Cleanup-Image /StartComponentCleanup` em nova janela do PowerShell).
11. **Controle de Conta (UAC)**: Lê `EnableLUA` e `ConsentPromptBehaviorAdmin` para alternar entre **Ativar (Padrão)** e **Silenciar Avisos** (pós-formatação).
12. **Hibernação e Boot**: Lê o estado atual e alterna **Hibernação** (`powercfg -h on/off`) e **Inic. Rápida** (`HiberbootEnabled`).
13. **Data, Hora e Fuso Horário**: Exibe o fuso UTC atual e o status do serviço `W32Time`, oferecendo **Sincronizar Hora** (`w32tm /resync /force`) e **Abrir Config.** (`timedate.cpl`).
14. **Plano de Energia** *(faixa larga)*: Detecta o esquema ativo e exibe 4 botões lado a lado (**Equilibrado**, **Alto Desempenho**, **Desempenho Máximo** via `powercfg` e **Mais Opções** abrindo `powercfg.cpl`).
15. **Chave de Ativação e Licença do Windows** *(faixa larga no rodapé da Página 2)*: Consulta `SoftwareLicensingProduct`, `SoftwareLicensingService` (`OA3xOriginalProductKey`) e `DigitalProductId`, exibindo status/canal e as duas chaves em linhas separadas com cópia em 1 clique (**Copiar Chave BIOS (OEM)** e **Copiar Chave do Sistema**).

---

## 5. Aba **Hardware** (Diagnóstico + Bateria + Rede + Área de Teste)
Carrega o inventário via CIM/WMI em segundo plano (com sobreposição completa de carregamento até a primeira leitura dos sensores), adapta a barra de sub-abas automaticamente (**7 abas em Desktop / 8 abas em Notebook**, ocultando **Bateria** quando não houver bateria presente) e inicializa `LibreHardwareMonitorLib.dll` + `HidSharp.dll` (local via `libs\` ou em memória via NuGet):

1. **CPU**: Uso atual (%) via sensor e contador do Windows (`% Processor Utility`), clock médio real (MHz), temperatura, VCore e potência (W) em tempo real, além de modelo, socket, núcleos/threads, clock base, caches L1/L2/L3 e botão **Abrir CPU-Z (CPU / Placa-Mãe / RAM)** — extrai `tools\Diag-CPU.zip` (ou baixa do GitHub no Modo Remoto) para `%TEMP%\CLI-Master-DiagCPU`, abre `cpuz_x64.exe`/`cpuz_x32.exe` e limpa tudo ao fechar o programa.
2. **Placa-Mãe**: Modelo do sistema, fabricante/produto/serial da placa-mãe e fabricante/versão/data da BIOS.
3. **Memória**: Uso de RAM em tempo real (GB e %) e seletor individual por pente/slot SMBIOS (capacidade, geração DDR, clock configurado/nominal, clock real do barramento, tensão, fabricante, Part Number e Serial).
4. **GPU**: Uso da GPU (%), temperatura, clock do núcleo e VRAM dedicada/compartilhada usada em tempo real, além de modelo, VRAM total, versão/data do driver, resolução/taxa de atualização e botão **Abrir GPU-Z (Detalhes da Placa de Vídeo)** — extrai `tools\Diag-GPU.zip` (ou baixa do GitHub no Modo Remoto) para `%TEMP%\CLI-Master-DiagGPU`, abre `Diag-GPU.exe` e limpa tudo ao fechar o programa.
5. **Discos**: Uso (%), leitura/gravação em MB/s e temperatura em tempo real (via sensores e fallback S.M.A.R.T. `Get-StorageReliabilityCounter`), inventário de unidades físicas (modelo, capacidade, tipo/barramento NVMe/SATA, firmware, serial e saúde) e botão **Abrir CrystalDiskInfo (S.M.A.R.T. Completo)** — extrai `tools\CrystalDiskInfo.zip` (ou baixa do GitHub no Modo Remoto) para `%TEMP%\CLI-Master-CrystalDiskInfo`, abre `DiskInfo64.exe`/`DiskInfo32.exe` e limpa tudo ao fechar a ferramenta.
6. **Bateria** *(exibida automaticamente apenas em notebooks)*: Leitura híbrida via `LibreHardwareMonitorLib` (`IsBatteryEnabled = $true`) + fallback nativo (`Win32_Battery` e `root\wmi`), barra verde em tempo real (carga, estado, tensão e potência), classificação de desgaste (`< 20%` Boa, `20%–40%` Moderado, `> 40%` Troca Recomendada), nota sobre leituras com carregador conectado e botão **Gerar Relatório Completo (HTML)** (`powercfg /batteryreport`, traduzido para PT-BR e limpo automaticamente ao fechar).
7. **Rede** *(100% nativa via `NetAdapter` / `NetTCPIP`)*: Destaca tipo (`Cabo` / `Wi-Fi`), velocidade do link (`LinkSpeed`), `IPv4` e modo atual do DNS (`DHCP`, `DNS Rápido` ou `Personalizado`), lista todos os adaptadores físicos (`[ATIVO]` / `[DESCONECTADO]`) com seletor automático se houver mais de 1 ativo e oferece **Adaptadores de Rede** (`ncpa.cpl`, com fallback Win 10/11), **Resetar Rede** (DNS + Winsock), **DNS Rápido (1.1/8.8)** e **DNS Autom. (DHCP)**.
8. **Área de Teste** *(Sensores + Estresse de CPU + Periféricos)*:
   - Painel consolidado de sensores (temperatura atual e pico máximo da CPU, uso, VCore/potência, GPU, discos e RPM das ventoinhas).
   - **Teste de Estresse de CPU** multi-runspace (**Multi-Thread 100%**, **Multi-Thread 50%** ou **Single-Thread**) com cronômetro ao vivo, dica resumida na linha do título e **Trava térmica automática (`92°C`)** ativada por padrão.
   - Card **Testes Rápidos de Periféricos** (3 modais temáticos Claro/Escuro):
     - **Testador de Teclado (ABNT2)**: mapa completo (`Esc`, `F1–F12`, `Ç`/acentos, Navegação/Setas e NumPad) com marcação em verde e botão **Limpar Teste**.
     - **Teste de Áudio (Estéreo)**: geração 100% em memória, dispositivos via `Win32_SoundDevice`, perfis (`Varredura 180 Hz -> 5000 Hz` padrão, `440 Hz`, `180 Hz`, `1000 Hz`, `3500 Hz`), duração (`2s`, `4s`, `8s`, `Loop`) e botões **Esquerdo (L)**, **Direito (R)**, **Ambos (L + R)** e **Parar Som**.
     - **Verificar Webcam e Driver**: lista apenas câmeras conectadas (`-PresentOnly`), status, driver e Hardware ID, nota informativa sobre não abrir vídeo ao vivo e atalho direto para o app **Câmera do Windows** quando disponível.
   - Rodapé com **Exportar Relatório (.txt)** (incluindo automaticamente **Bateria**, quando presente, e **Rede**), **Atualizar Hardware** e checkbox **Tempo Real** (atualização a cada `1,5s`).
