# ii Calculator

Abra pelo launcher procurando por “calculadora”, ou execute `qs -p apps/calculator.qml` na raiz do ii. O cartão de Calculator em Apps controla a disponibilidade e o modo flutuante. Em Atalhos do Hyprland, a opção usa **Super + Alt + K**, pois Super + Alt + C já pertence ao Calendar. A instalação não grava atalhos pessoais.

A janela abre com 420 × 820 e aceita até 360 × 680 como mínimo. A partir de 900 px, a navegação vai para a lateral. A partir de 1100 px, ela abre expandida. A largura é a da janela em pixels lógicos, independentemente do monitor. O teclado científico fica sempre disponível na calculadora ampla.

## Uso

| Teclas | Ação |
|---|---|
| 0–9, ponto e vírgula | Digitar na calculadora ou no conversor |
| + − * / ^ % ! ( ) | Operadores e parênteses |
| Enter ou = | Calcular, fechando parênteses em aberto |
| Backspace / Delete | Apagar a última entrada / limpar |
| S, C, T, L, G, R, P, E | Seno, cosseno, tangente, ln, log, raiz, π e e no modo científico |
| Ctrl+1 a Ctrl+4 | Calculadora, histórico, conversão e ajustes |
| Ctrl+F | Buscar no histórico |
| Ctrl+C / Ctrl+V | Copiar resultado ou conversão / colar valores e expressões |
| Esc | Fechar o seletor ou diálogo, limpar a busca ou sair |
| Ctrl+W / Ctrl+Q | Salvar e sair |

O toque longo no visor copia o resultado. A última conta no topo recupera a entrada. No seletor de unidades, escolher a unidade do outro lado inverte a conversão. Na confirmação de limpeza, Enter confirma e Esc cancela.

## Arquitetura

- O processo independente usa os singletons de `apps/`. O shell apenas lança ou reativa a janela. O alvo do shell é `calculatorApp`, com open, openPage, close, quit e toggle. O processo expõe `calculator`, com open, openExpr e quit. As páginas aceitas são calc, history, convert e settings.
- `CalculatorAppContent.qml` carrega a página atual por URL. Painel, seletor, diálogo e som são criados sob demanda. O clique de tecla é um WAV curto local. O único comando externo do app é a fixação da janela pelo Hyprland.
- `../services/CalculatorService.qml` concentra ações, prévia, conversão e histórico. O estado v1 fica em `Directories.appsState/calculator.json`, com gravação adiada por 1 s e síncrona ao fechar. A expressão em edição e a busca são transitórias. Alterar “Abrir em” redefine o modo salvo. Uma troca posterior pelo seletor da calculadora salva o último modo usado.
- `logic/CalculatorLogic.js` contém o parser descendente, validação, formatação, agrupamento e fatores offline. Execute `node --test tests/calculator_logic.test.cjs` na raiz do ii.

## Button alignment audit

| Controle | Alinhamento |
|---|---|
| Algarismos, operadores, AC, funções científicas, Ans, apagar, copiar e igual | Um texto ou símbolo centralizado na célula |
| Básico/Científico, Graus/Rad e Básico/Cient. | Grupo central no GroupButton, com segmentos iguais |
| Limpar, Limpar histórico, Cancelar e confirmação | RowLayout central, margens simétricas e ícone opcional |
| Categorias, casas decimais, formatos, DEG/RAD e seletores de unidade | Grupo central, ícone ausente retirado do layout e alvo mínimo de 44 px |
| Navegação inferior | Grupo central na pílula selecionada, demais ícones centrados em fatias iguais |
| Troca de unidades, fixar, fechar, recolher e restaurar | Símbolo de dimensões explícitas no centro |
| Navegação lateral e linhas de histórico, ajustes e unidades | Eixo vertical comum, conteúdo à esquerda no modo expandido |

Com `II_CALC_DEBUG_GUIDES=1`, as guias cruzam o centro dos controles. Inspeção das guias e verificação geométrica dos grupos visíveis em en_US e pt_BR, inclusive sem ícones, sem desvios superiores a 0,5 px em cada eixo.

## Validação e diferenças

Referências locais do projeto Calculator, com os 15 estados de interface e o quadro Spec. A comparação usou o HTML em Chrome headless e o próprio conteúdo QML renderizado em Xvfb, com tokens blue-light e blue-dark em arquivos temporários. Os exemplos de histórico só existem na verificação. Os testes incluíram 360 × 680, 420 × 820, 900 px e 1280 × 780. A sessão virtual não acessou a tela do usuário nem executou chamadas de IPC do Quickshell.

- A precisão automática mantém até 12 algarismos significativos também no conversor amplo. O quadro WideConvert abrevia o exemplo para 5,74147.
- O histórico desligado mantém as contas durante a sessão e salva uma lista vazia. O protótipo deixa de inserir contas nesse caso. As fixadas ficam fora do limite de 200 entradas.
- Em janelas compactas altas, o visor ou os cartões do conversor absorvem a altura excedente. A barra segue a transparência de colLayer0. Nos ajustes compactos, CalcNavBlur combina duas passagens de MultiEffect com o EdgeFadeMask do Gallery. O renderizador de software do Qt mantém a rolagem sem o shader.
- O teclado de conversão tem quatro linhas conforme a grade efetiva do HTML, com zero ocupando duas colunas. A altura compacta das teclas respeita o máximo de 84 px.
- A forma do ornamento usa o MaterialShape do shell. A rasterização, as métricas de fonte e a forma podem variar em relação ao SVG e ao CSS. Sem suporte ao recorte acelerado, o visor continua utilizável mesmo se o ornamento não aparecer.
- A fixação exibe “Indisponível aqui” fora do Hyprland. O despacho de fixação, o foco por IPC, o atalho global, o launcher e o cartão de Apps precisam de validação na sessão real. A opção de som carregou com uma saída PipeWire virtual.

## Desempenho observado

Medições em pt_BR com instância isolada, pelo mapeamento da janela e por `/proc/PID/smaps_rollup`. A coluna OpenGL usa Mesa via CPU em Xvfb. A outra usa o renderizador de software do Qt. Nenhum backend é forçado no app.

| Métrica | OpenGL virtual | Qt software | Meta |
|---|---:|---:|---:|
| Abertura quente | 179 ms | 154 ms | < 300 ms |
| PSS em repouso | 144,3 MiB | 73,4 MiB | ≤ 110 MiB |
| Após visitar as páginas | 159,9 MiB | 83,9 MiB | aumento ≤ 10 MiB |
| Após mais 20 ciclos de calculadora, histórico e conversão | 172,5 MiB | 88,1 MiB | aumento ≤ 3 MiB |
| CPU em repouso | 0 ticks adicionais | 0 ticks adicionais | 0% |
| Filhos em repouso | 0 | 0 | 0 |
| Processo após fechar | encerrado | encerrado | 0 MiB |

A meta de memória inicial foi atingida apenas no renderizador de software do Qt. Os aumentos após navegação excederam as metas nos dois ambientes. A medição não caracteriza o uso de GPU na sessão Hyprland. Fechar e reabrir preservou contas, modo e unidades. O teste de desligar o histórico confirmou a lista vazia em disco e a preservação em memória.
