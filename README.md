# CLI Master Win

Suíte completa com interface gráfica nativa para Windows 10/11 voltada para bancada técnica: **Gestão Completa de Drivers (Backup, Restauração Offline e Drivers Online Controlados)**, **Otimização Modular com Seleção Múltipla (Perfis `.ps1`)**, **Personalização de Interface**, **Controle e Manutenção de Sistema (em 2 Páginas)** e **Diagnóstico/Estresse de Hardware**, com seletor inteligente de tema (**Automático**, **Escuro** e **Claro** calibrado para alto contraste — evita recarregamentos quando o tema visual efetivo já está ativo), funcionando em **Modo Local** (pendrive/pasta) e **Modo Remoto via Git**.

O código principal reside em **um único arquivo** (`CLI-Master-Win.ps1` v2.5.0), acompanhado das pastas modulares **`scripts/`** (perfis de otimização `.ps1`), **`apps/`** (listas externas de remoção de aplicativos), **`libs/`** (DLLs de sensores) e **`tools/`** (utilitários portáteis). Para facilitar a execução local por duplo clique em máquinas com restrição de `ExecutionPolicy`, o repositório também inclui o atalho `Iniciar.bat`.

---

## Modo A: Execução Remota via Git (Sem mídia física)

Como roda diretamente em memória, **não é bloqueado pela `ExecutionPolicy` do PowerShell** e não precisa do `Iniciar.bat`. Os perfis da pasta `scripts/`, as listas de `apps/`, as DLLs de sensores e as ferramentas portáteis de `tools/` são carregados automaticamente sob demanda.

1. Abra o **PowerShell como Administrador** na máquina alvo (com acesso à internet).
2. Execute o comando abaixo:

```powershell
irm "https://raw.githubusercontent.com/marllonferreira/CLI-Master-Win/main/CLI-Master-Win.ps1" | iex
```

---

## Modo B: Execução Local (Pendrive, HD externo ou pasta)

1. Copie `CLI-Master-Win.ps1`, `Iniciar.bat` e as pastas `scripts/`, `apps/`, `libs/` e `tools/` para a mesma pasta (ou para o pendrive).
2. Dê um **duplo clique em `Iniciar.bat`**.
   - O `Iniciar.bat` verifica se o `CLI-Master-Win.ps1` está na mesma pasta, desbloqueia o arquivo (`Unblock-File -LiteralPath`, seguro para caminhos com espaços ou apóstrofos) e inicia o PowerShell com `-ExecutionPolicy Bypass -STA`.
   - Caso não esteja como Administrador, o próprio `CLI-Master-Win.ps1` solicitará a elevação automática.

*(Opcional: se preferir rodar direto sem o `.bat`, abra o PowerShell e execute: `powershell -NoProfile -ExecutionPolicy Bypass -STA -File ".\CLI-Master-Win.ps1"`).*

---

## Funcionalidades (6 Abas Principais)

> Consulte o manual completo com todas as funções e descrições detalhadas em **[FUNCOES.md](FUNCOES.md)**.

1. **Drivers** *(Unificada em 3 Sub-Abas)*:
   - **Backup**: Carregamento sob demanda em segundo plano (botão **Carregar Lista de Drivers** via Runspace, sem travar a tela), marcando os drivers de terceiros por padrão ou permitindo filtrar por categoria (`Vídeo`, `Rede`, `Áudio`, `Bluetooth`, `Outros`). Possui checkboxes integrados na mesma linha de **Iniciar Backup** (`Abrir pasta ao concluir` e `Alertar backup na unidade C:`), proteção contra sobrescrita e geração de `info-backup.txt` com nomes de pasta legíveis (`<Categoria>_<Fabricante>_<Driver>`).
   - **Restaurar**: Valida se a pasta (ou subpasta única imediata) contém `info-backup.txt` gerado pela ferramenta e compara **Marca** e **Modelo** do backup com o computador atual (exibindo alerta de confirmação **Hardware Diferente** caso pertença a outro equipamento); permite **Restaurar Tudo** ou **Restaurar Selecionados** via `pnputil.exe` em segundo plano com log detalhado.
   - **Drivers Online**: Verifica automaticamente a conectividade com a internet antes de liberar a busca (exibindo orientação para instalar o driver de rede offline caso esteja sem conexão). Salva o estado original do Windows Update (incluindo pausa de 20 anos até 2046 ou bloqueios via Registro), aplica temporariamente a política `AUOptions = 2` (*Apenas Notificar*) para impedir downloads automáticos do Windows, filtra duplicados antigos por Hardware ID e realiza o download e instalação **driver por driver** com barra de progresso real, aviso de reinicialização (`RebootRequired`), botões **Exportar Lista** e **Exportar Log** em `.txt` e restauração automática do bloqueio ao final.
2. **Scripts (Perfis Modulares `.ps1` com Seleção Múltipla + Debloat de Apps)** *(antiga aba Otimização)*:
   - Carrega dinamicamente os perfis `.ps1` da pasta **`scripts/`** (no Modo Local lê diretamente do disco; no Modo Remoto busca automaticamente no repositório GitHub).
   - Interface organizada **lado a lado** (**lista paginada à esquerda** com `8` itens por página + painel **Detalhes do Perfil à direita**), extraindo `# Titulo:` e `# Desc:` do cabeçalho de cada script, com **busca em tempo real**, **checkboxes individuais para execução múltipla combinada** (inclusive entre páginas), contador de perfis marcados, botão **Limpar Seleção** e janela **Ver Código do Script...** (redimensionável e com botão de cópia).
   - Disponibiliza funções auxiliares nativas (`Remove-Packages`, `Set-AdapterDns`, `Set-PowerPlan`, `Set-RegValue`, `Set-ServiceStartup` e `Set-TaskState`) e remove automaticamente comandos internos conflitantes dos scripts `.ps1` (como pontos de restauração duplicados ou reinícios prematuros do Explorer nos formatos antigo e novo do WinScript).
   - Painel inferior com opção centralizada **Criar ponto de restauração antes de executar**, seleção individual carregada dinamicamente de **`apps/microsoft-apps.ps1`** e **`apps/terceiros-apps.ps1`** (compatível diretamente com scripts exportados do WinScript), opção **Executar MAS (Ativação Win/Office)** e **Reiniciar Windows Explorer ao finalizar** como última etapa em janela do PowerShell ajustada à altura útil da tela.
3. **Downloads (Catálogo Modular `apps/downloads.txt` com Verificação Sob Demanda)**:
   - **Lazy loading e cache**: não atrasa a inicialização do programa; testa a conectividade (`Test-InternetConnectionFast`, timeout de `3s`) e lê `apps/downloads.txt` apenas na primeira abertura da aba (no Modo Local lê do disco; no Modo Remoto faz uma única requisição direta ao GitHub raw).
   - **Modo Offline**: caso não haja internet, exibe tela informativa com o botão **Verificar Novamente**.
   - **Modo Online**: interface **lado a lado** com busca em tempo real, filtro por categoria (`New-StyledComboBox`), lista paginada (`10` itens por página com badge de categoria), painel de detalhes com **Copiar Link** e botão principal **Abrir Link** (validando `http://` ou `https://`).
4. **Interface**:
   - Grade compacta de **3 colunas × 5 linhas** (15 itens na Página 1 no Windows 11 e 10 no Windows 10, com paginação dinâmica e filtragem automática de recursos exclusivos do Windows 11), `ToolTip` global com a descrição completa ao passar o mouse, detecção de estado atual e alternância reversível (1 clique) para até 15 ajustes visuais (incluindo **Ocultar Widgets / Notícias**, **Caixas de Seleção no Explorer** e ativação completa do Visualizador de Fotos Clássico com associações de arquivo).
5. **Sistema** *(Organizada em 2 Páginas — 15 Cards)*:
   - **Página 1 (Acesso Rápido de Bancada — 9 Cards)**: **Atalhos Rápidos de Manutenção** em grade `2 × 5` (Serviços, Painel de Controle, Dispositivos, Pasta Temp, Editor de Registro, **Programas** [`appwiz.cpl`], Gerenc. de Disco, Agendador Tarefas, Config. do Sistema e Conexões de Rede), **Política do Windows Update** (pausa oficial de 20 anos), **Windows Defender** (status e CPU Scan 25%/50%), **Ponto de Restauração** (status do último ponto + modal dedicado para nome personalizado + Proteção do Sistema), **Boot e Recuperação** (`UEFI`/`Legacy`, `Secure Boot`, **Reiniciar p/ BIOS** e **Opções Avanç. WinRE**), **Impressão e Spooler** (Ligar/Desligar, Reiniciar e Limpar Fila), **Contas e Usuários Locais** (contador de contas ativas + modais dedicados **Criar Usuário** e **Gerenciar Usuários** com controle de permissão Admin/Padrão, ativação, senha e exclusão), **Manutenção e Reparo** (`Limpar Temp`, `SFC Scannow`, `DISM Repair`) e **Diagnóstico de Tela Azul (BSOD)** (leitura nativa de `WER 1001` e `Kernel-Power 41`, 33 códigos mapeados em PT-BR, filtro, **Abrir Minidump**, **Pesquisar na Web** e exportação `.txt`).
   - **Página 2 (Ferramentas Complementares — 6 Cards)**: **Limpeza Profunda e Disco** (espaço livre C:, `cleanmgr.exe` e limpeza `WinSxS` via DISM), **Controle de Conta (UAC)**, **Hibernação e Boot** (`Alternar Hibern.` e `Inic. Rápida`), **Data, Hora e Fuso Horário** (`Sincronizar Hora` via `W32Time` e `timedate.cpl`), faixa larga de **Plano de Energia** (`Equilibrado`, `Alto Desempenho`, `Desempenho Máximo` e `Mais Opções` [`powercfg.cpl`]) e faixa larga de **Chave de Ativação e Licença do Windows** (cópia com 1 clique da chave BIOS OEM e chave do sistema).
5. **Hardware**:
   - Diagnóstico completo e monitoramento em tempo real com barra de sub-abas dinâmica (**7 abas em Desktop / 8 abas em Notebook**, exibindo **Bateria** automaticamente apenas em notebooks): **CPU** (**CPU-Z** portátil), **Placa-Mãe**, **Memória**, **GPU** (**GPU-Z** portátil), **Discos** (**CrystalDiskInfo** portátil), **Bateria** (saúde/desgaste híbrido DLL + WMI e relatório HTML em PT-BR via `powercfg /batteryreport`), **Rede** (`LinkSpeed`, adaptadores físicos ativos/desconectados, Reset DNS+Winsock, DNS Rápido `1.1.1.1/8.8.8.8` e DHCP) e **Área de Teste** (sensores, estresse de CPU com trava térmica `92°C` e card **Testes Rápidos de Periféricos** com modais de **Teclado ABNT2**, **Áudio Estéreo em memória** e **Diagnóstico Técnico de Webcam**).
   - Monitoramento em tempo real de temperaturas, VCore, potência (W), uso de CPU/RAM/GPU, clocks, atividade de disco, bateria e ventoinhas via `libs\LibreHardwareMonitorLib.dll` + `libs\HidSharp.dll` (no Modo Remoto, carrega automaticamente em memória e limpa arquivos temporários; ao fechar a janela, encerra processos portáteis e limpa pastas temporárias).
   - Exportação de relatório consolidado `.txt` incluindo automaticamente as seções de **Bateria** (quando presente) e **Rede**.

---

## Estrutura de Pastas

### Estrutura do Repositório
```text
CLI-Master-Win/
├── Iniciar.bat
├── CLI-Master-Win.ps1
├── README.md
├── FUNCOES.md
├── REGRAS_PROJETO.md
├── LICENSE
├── libs/
│   ├── HidSharp.dll
│   └── LibreHardwareMonitorLib.dll
├── tools/
│   ├── CrystalDiskInfo.zip
│   ├── Diag-CPU.zip
│   └── Diag-GPU.zip
├── scripts/
│   └── *.ps1
└── apps/
    ├── downloads.txt
    ├── microsoft-apps.ps1
    └── terceiros-apps.ps1
```

### Estrutura de Backup de Drivers Gerada
```text
<Unidade_ou_Pasta_Escolhida>\Backup_Drivers\
└── <win-11>_<Marca>_<Modelo>\
    ├── info-backup.txt
    ├── Video_Intel_Corporation_iigd_dch\
    └── Audio_Realtek_Semiconductor_rtkvhd64\
```
