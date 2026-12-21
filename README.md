# CLI Master Win

Suíte completa com interface gráfica nativa para Windows 10/11 voltada para bancada técnica: **Gestão Completa de Drivers (Backup, Restauração Offline e Drivers Online Controlados)**, **Otimização Modular (Perfis `.ps1`)**, **Personalização de Interface**, **Controle e Manutenção de Sistema** e **Diagnóstico/Estresse de Hardware**, com seletor de tema (**Automático**, **Escuro** e **Claro**), funcionando em **Modo Local** (pendrive/pasta) e **Modo Remoto via Git**.

O código principal reside em **um único arquivo** (`CLI-Master-Win.ps1` v2.2.0), acompanhado das pastas modulares **`scripts/`** (perfis de otimização `.ps1`), **`apps/`** (listas externas de remoção de aplicativos), **`libs/`** (DLLs de sensores) e **`tools/`** (utilitários portáteis). Para facilitar a execução local por duplo clique em máquinas com restrição de `ExecutionPolicy`, o repositório também inclui o atalho `Iniciar.bat`.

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

## Funcionalidades (5 Abas Principais)

> Consulte o manual completo com todas as funções e descrições detalhadas em **[FUNCOES.md](FUNCOES.md)**.

1. **Drivers** *(Unificada em 3 Sub-Abas)*:
   - **Backup**: Carregamento sob demanda em segundo plano (botão **Carregar Lista de Drivers** via Runspace, sem travar a tela), marcando os drivers de terceiros por padrão ou permitindo filtrar por categoria (`Vídeo`, `Rede`, `Áudio`, `Bluetooth`, `Outros`). Possui checkboxes integrados na mesma linha de **Iniciar Backup** (`Abrir pasta ao concluir` e `Alertar backup na unidade C:`), proteção contra sobrescrita e geração de `info-backup.txt` com nomes de pasta legíveis (`<Categoria>_<Fabricante>_<Driver>`).
   - **Restaurar**: Valida se a pasta (ou subpasta única imediata) contém `info-backup.txt` gerado pela ferramenta; permite **Restaurar Tudo** ou **Restaurar Selecionados** via `pnputil.exe` em segundo plano com log detalhado.
   - **Drivers Online**: Verifica automaticamente a conectividade com a internet antes de liberar a busca (exibindo orientação para instalar o driver de rede offline caso esteja sem conexão). Salva o estado original do Windows Update (incluindo pausa de 20 anos até 2046 ou bloqueios via Registro), aplica temporariamente a política `AUOptions = 2` (*Apenas Notificar*) para impedir downloads automáticos do Windows, filtra duplicados antigos por Hardware ID e realiza o download e instalação **driver por driver** com barra de progresso real, aviso de reinicialização (`RebootRequired`), botões **Exportar Lista** e **Exportar Log** em `.txt` e restauração automática do bloqueio ao final.
2. **Otimização (Perfis Modulares `.ps1` + Debloat de Apps)**:
   - Carrega dinamicamente os perfis `.ps1` da pasta **`scripts/`** (no Modo Local lê diretamente do disco; no Modo Remoto busca automaticamente no repositório GitHub).
   - Extrai `# Titulo:` e `# Desc:` do cabeçalho de cada script, com **busca em tempo real**, **lista paginada** (6 itens por página), botão **Limpar Seleção** e janela **Ver Código do Script...** (redimensionável e com botão de cópia) para revisar antes de executar.
   - Disponibiliza funções auxiliares nativas (`Remove-Packages`, `Set-AdapterDns`, `Set-PowerPlan`, `Set-RegValue`, `Set-ServiceStartup` e `Set-TaskState`) para todos os scripts `.ps1`.
   - Painel inferior com seleção individual carregada dinamicamente de **`apps/microsoft-apps.ps1`** e **`apps/terceiros-apps.ps1`** (compatível diretamente com scripts exportados do WinScript), opção **Executar MAS (Ativação Win/Office)** ao final e **Reiniciar Windows Explorer ao finalizar** como última etapa.
3. **Interface**:
   - Painel paginado de personalização visual do Windows 10/11 (com filtragem automática de recursos exclusivos do Windows 11) com **detecção de estado atual** e **alternância reversível (1 clique)** para até 13 ajustes: Modo Escuro/Claro, Menu de Contexto Clássico (Win10/Win11), Visualizador de Fotos Clássico, Extensões de Arquivos, Finalizar Tarefa na barra, Arquivos Ocultos, Barra de Tarefas à esquerda/centro, Apps Recentes no Iniciar, Página Inicial das Configurações, Ícones na Área de Trabalho (Este Computador e Usuário), Ocultar Pesquisa na Barra de Tarefas, Ocultar Botão Visão de Tarefas e Remover Início/Galeria (ou abrir Explorer em Este Computador).
4. **Sistema**:
   - Painel paginado com **8 cards de controle e diagnóstico** (4 por página): **Atalhos Rápidos de Manutenção** (Serviços, Painel de Controle, Dispositivos, Pasta Temp e Editor de Registro), **Windows Update** (Padrão, Pausa oficial de 20 anos até 2046 e atalho direto), **Windows Defender** (diagnóstico de Tempo Real/Tamper Protection/Assinaturas, limitar CPU Scan em 25%/50% e atalho direto), **Hibernação, Fast Startup e Ponto de Restauração** (sem trava de 24h), **Controle de Conta de Usuário (UAC)** (Ativo ou Silencioso pós-formatação), **Manutenção e Reparo Rápido** (Limpar Temporários, `sfc /scannow` e `DISM /RestoreHealth`), **Planos de Energia** (Equilibrado, Alto Desempenho, Desempenho Máximo) e **Chave de Ativação e Licença do Windows** (status de ativação e cópia com 1 clique da chave BIOS OEM e chave instalada do sistema).
5. **Hardware**:
   - Diagnóstico completo e monitoramento em tempo real dividido em 6 sub-abas: **CPU** (com atalho integrado para **CPU-Z** portátil via `tools\Diag-CPU.zip`), **Placa-Mãe**, **Memória**, **GPU** (com atalho integrado para **GPU-Z** portátil via `tools\Diag-GPU.zip`), **Discos** (NVMe/SATA, Firmware, S.M.A.R.T. e atalho integrado para **CrystalDiskInfo** portátil via `tools\CrystalDiskInfo.zip`) e **Sensores & Estresse**.
   - Monitoramento em tempo real de temperaturas, VCore, potência (W), uso de CPU/RAM/GPU, clocks, atividade de disco e ventoinhas via `libs\LibreHardwareMonitorLib.dll` + `libs\HidSharp.dll` (no Modo Remoto, carrega automaticamente em memória e limpa arquivos temporários; ao fechar a janela, encerra processos portáteis e limpa pastas temporárias).
   - Teste de estresse de CPU (**Multi-Thread 100%**, **Multi-Thread 50%** ou **Single-Thread**) com trava térmica automática seletiva (`92°C`) marcada por padrão e exportação de relatório `.txt`.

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
