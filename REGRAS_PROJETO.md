# Regras Técnicas e Convenções do Projeto

Este documento registra as regras obrigatórias para qualquer manutenção futura neste repositório (por desenvolvedores ou por IA).

## 1. Codificação e Formato do Script PowerShell (`CLI-Master-Win.ps1`)
- **100% ASCII puro sem BOM**: Todo o arquivo `CLI-Master-Win.ps1` (código, strings e comentários) deve conter apenas caracteres ASCII (`0x00–0x7F`), sem BOM (`0xEF 0xBB 0xBF`). Isso garante leitura idêntica tanto no Windows PowerShell 5.1 local quanto na execução remota via `irm ... | iex` (evitando o erro vermelho de caractere `U+FEFF` no início do `iex`).
- **Zero caracteres não-ASCII em strings**: Todas as strings exibidas na interface gráfica, caixas de diálogo e arquivos gerados (`info-backup.txt`) devem usar escapes Unicode (`$([char]0xXXXX)`) para letras acentuadas (e `\uXXXX` dentro de regexes). Isso garante 100% de compatibilidade tanto na execução local quanto via `irm ... | iex`.

## 2. Arquitetura e Execução
- **Fonte única de verdade**: Toda a lógica e interface gráfica devem residir em um único arquivo principal (`CLI-Master-Win.ps1`).
- **Modo Local (Pendrive/Pasta)**: Utilizar o lançador `Iniciar.bat`, que remove eventual bloqueio de internet (`Unblock-File`) e executa com `-ExecutionPolicy Bypass -STA`.
- **Modo Remoto (Git)**: Executar via `irm "<URL_RAW>" | iex` em um PowerShell aberto como Administrador.

## 3. Segurança em Testes
- **Nunca** executar comandos de restauração (`pnputil /add-driver ... /install`) ou remoção de drivers na máquina de desenvolvimento. Validar apenas a sintaxe e o carregamento da interface gráfica; testes reais de restauração devem ser feitos exclusivamente em máquina de teste ou VM.

## 4. Ordem de Execução na Aba Otimização
- **`Executar MAS (Microsoft Activation Scripts)` sempre por último**: Quando habilitado, o MAS (`irm "https://get.activated.win" | iex`) deve ser **sempre** a última etapa de otimização executada antes do reinício opcional do Windows Explorer (ou seja, será a penúltima ação se `Reiniciar Windows Explorer ao finalizar` estiver marcado, e a última caso contrário). Por isso ele fica como controle dedicado no painel inferior e não dentro da lista geral.
