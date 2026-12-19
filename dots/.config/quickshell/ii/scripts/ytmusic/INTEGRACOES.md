# Discord e Last.fm no ii Música

As duas integrações começam desligadas. Cada uma funciona sem a outra.
A configuração pelo terminal é uma alternativa enquanto as telas de
preferências estão em desenvolvimento. Feche o ii Música antes de alterar
preferências pelo terminal e abra-o de novo depois. O comando inicia um
processo de configuração separado, sem publicar atividade ou enviar a fila.

```sh
cd ~/.config/quickshell/ii/scripts/ytmusic
./integrations status
```

## Discord

1. Acesse o [Discord Developer Portal](https://discord.com/developers/applications).
2. Crie uma aplicação chamada **ii Music**. Em **General Information**, copie
   o **Application ID** numérico. O ícone é opcional. Para a presença básica
   não são necessários bot, token de usuário ou Client Secret.
3. Execute o comando abaixo e cole o ID quando solicitado.

```sh
read -r 'id_discord?Application ID do Discord: '
./integrations discord "$id_discord"
```

O exemplo de leitura usa Zsh. Também é possível informar o número diretamente
após `./integrations discord`. Esse comando ativa o compartilhamento no próximo
início do player. Mantenha o cliente desktop em execução. No Vesktop, habilite
o arRPC e confira as preferências de privacidade de atividade. A integração
procura um socket Unix do próprio usuário, inclusive em diretórios Flatpak.
Usa [SET_ACTIVITY](https://docs.discord.com/developers/topics/rpc#SET_ACTIVITY)
com tipo Listening. A apresentação de imagens, tempo e botão depende do cliente.
O botão abre a URL pública da faixa e nunca recebe uma URL de stream.

## Last.fm

1. Entre no [cadastro de aplicações do Last.fm](https://www.last.fm/api/account/create).
   Sugestão de nome: **ii Music**. Descrição sugerida: “Cliente desktop de
   música para Linux com Now Playing e scrobbling opcional”. Use os dados
   reais do responsável. O [fluxo desktop](https://www.last.fm/api/desktopauth)
   não usa servidor de callback.
2. Guarde **API Key** e **Shared Secret** localmente. O primeiro comando a
   seguir solicita os dois valores sem eco no terminal e os salva no Secret
   Service pelo `secret-tool`. Não os inclua em arquivos de configuração,
   commits, argumentos de linha de comando ou mensagens.
3. Execute o segundo comando, autorize no navegador e pressione Enter no
   terminal. O comando habilita o Last.fm depois da autorização.

```sh
./integrations lastfm-keys
./integrations lastfm-login
```

A chave de sessão fica no mesmo item do chaveiro. O identificador do item
é `application=ii-music` e `type=lastfm`. A desconexão local apaga a sessão e
a fila pendente dessa conta, preservando as credenciais do aplicativo.
Para revogar a autorização no servidor, use as configurações do Last.fm.

```sh
./integrations lastfm-logout
```

O [scrobble](https://www.last.fm/api/scrobbling) exige duração superior a
30 segundos e pelo menos metade da música ou quatro minutos de escuta,
o que vier primeiro. A contagem usa o avanço real reportado pelo mpv,
desconsiderando saltos e pausas. Preparar a próxima faixa não gera eventos.
O horário é o início da escuta elegível. Sem artista suficiente o envio é
suprimido. Sempre que possível, forneça metadados do catálogo para evitar
que nomes de canais substituam nomes artísticos.

## Privacidade e armazenamento

```sh
./integrations set private=on
./integrations set private=off
./integrations set discord=off
./integrations set lastfm=off
./integrations set nowPlaying=off offline=on scrobble=on
```

O modo privado persiste até ser desativado. Remove a presença do Discord,
suspende os novos envios ao Last.fm e a sincronização explícita de histórico
do ii Música com o YouTube. Não desfaz envios anteriores, não torna a
conexão anônima e não remove imediatamente um Now Playing já aceito pelo
Last.fm. Os pedidos pendentes de escutas anteriores podem voltar a ser
enviados ao reativar a integração.

Os arquivos ficam em `$XDG_STATE_HOME/ii-music/integrations` ou
`~/.local/state/ii-music/integrations`, com diretório criado em 0700 e
arquivos em 0600. `settings.json` contém as preferências e o ID público
do Discord. Os arquivos `pending-*.json` contêm metadados de escuta em
texto simples, separados por conta. A fila guarda até 1.000 registros,
descartando os mais antigos acima desse limite. O envio é em lotes de até
50, com novas tentativas em falhas temporárias de 15 segundos a 15 minutos
enquanto o backend está ativo. A sessão inválida exige nova autorização.
Desligar `offline` suspende o uso da fila e não apaga os registros anteriores.
O modo `--silent` bloqueia compartilhamento e login durante os testes.

## Contrato JSONL para o frontend

Cada linha abaixo é uma operação independente. A interface usa o processo
já aberto, com mudanças de preferência aplicadas imediatamente. Consulte
`integrations` ao abrir a página e novamente após operações assíncronas.

```jsonl
{"op":"integrations","id":1}
{"op":"integrationsSet","id":2,"preferences":{"hidePaused":true,"cover":true,"progress":true}}
{"op":"integrationsSet","id":3,"preferences":{"private":true}}
{"op":"trackMetadata","id":4,"videoId":"wU26xVT_vBU","title":"Título","artists":["Artista"],"album":"Álbum","duration":220,"type":"song"}
```

- `integrationsSet` aceita atualizações parciais. `discordId` é string
  numérica de 16 a 20 dígitos. Os demais campos são booleanos.
- Inativos por padrão: `discord`, `lastfm`, `private`, `podcasts`, `uploads`.
- Ativos por padrão quando o respectivo serviço está habilitado: `cover`,
  `album`, `progress`, `button`, `hidePaused`, `nowPlaying`, `scrobble`, `offline`.
- `lastfmLogin` inicia autorização pelo navegador. `lastfmFinish` troca o
  token pela sessão no **mesmo processo**. Em caso de `authorization_pending`,
  permita tentar novamente. O frontend deve habilitar `lastfm` explicitamente
  após o sucesso. `lastfmSync` agenda envio. `lastfmLogout` desconecta e
  apaga pendências, portanto exiba confirmação antes de usá-lo.
- Resposta de estado: `preferences`, `discordStatus`, `lastfmStatus`,
  `username`, `pending`, `lastSync` (segundos Unix), `ignored` e `silent`.
  O Discord só conecta durante reprodução elegível. A consulta do CLI
  mostra apenas preferências persistidas.
- `trackMetadata` complementa o catálogo e o extrator. Passe `videoId`,
  `title`, `artists` (lista de strings) ou `artist`, `album`, `duration` em
  segundos, `thumbnail` ou `coverUrl` e `type` (`song`, `episode`, `upload`).
  Envie o tipo antes de tocar conteúdo sensível. A exclusão de podcasts
  depende da classificação disponível. O índice é limitado a 160 faixas.
  Só a faixa que começou a tocar é compartilhada.

## Validação

Execute `(cd kotlin && ./gradlew test)`. Os testes de integração usam um
socket temporário e respostas simuladas, sem credenciais. Para a validação
real, confira uma faixa pública no Discord, pause, retome, mude a posição e
ative o modo privado. No Last.fm use uma faixa conhecida e verifique Now
Playing e um único registro após o limite de escuta. Esse último teste
modifica o histórico real da conta.
