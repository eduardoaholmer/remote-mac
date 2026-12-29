# Protocolo, versão 1

Mensagens JSON em texto sobre WebSocket. Todas têm o mesmo envelope:

```json
{ "version": 1, "type": "input.mouse.move", "requestId": "c12", "payload": { "deltaX": 10, "deltaY": -5 } }
```

`requestId` tem de 1 a 64 bytes. A resposta repete o `requestId` do pedido.

## Do iPhone para o Mac

| Tipo | Payload | Antes de autenticar |
| --- | --- | --- |
| `pair.request` | `code` (6 dígitos), `deviceName` (1 a 40 caracteres) | Sim |
| `auth.response` | `deviceId`, `proof` (hex, 32 bytes), `grant` opcional (32 bytes) | Sim |
| `heartbeat.ping` | `{}` | Não |
| `system.status.get` | `{}` | Não |
| `control.enroll` | `clientData`, `attestation` | Não |
| `control.unlock` | `clientData`, `authenticatorData`, `signature` | Não |
| `control.lock` | `{}` | Não |
| `input.mouse.move` | `deltaX`, `deltaY` (até 4000 em módulo) | Não |
| `input.mouse.point` | `x`, `y`, de 0 a 1, na tela transmitida | Não |
| `input.mouse.scroll` | `deltaX`, `deltaY`, em pixels (até 4000 em módulo) | Não |
| `input.mouse.click` | `button` (`left`, `right`), `count` (1 ou 2) | Não |
| `input.mouse.drag` | `phase` (`start`, `end`) | Não |
| `input.keyboard.text` | `text` (1 a 2000 unidades UTF-16, sem controles além de quebra de linha e tab) | Não |
| `input.keyboard.key` | `key`, `modifiers` (`control`, `option`, `shift`, `command`) | Não |
| `screen.start` | `quality` (`light`, `balanced`, `sharp`) | Não |
| `screen.shown` | `sequence` do quadro mostrado | Não |
| `screen.stop` | `{}` | Não |
| `terminal.open` | `columns` (10 a 500), `rows` (3 a 300) | Não |
| `terminal.resize` | `columns`, `rows` | Não |
| `terminal.input` | `text`, até 2000 unidades UTF-16, com teclas de controle | Não |
| `terminal.shown` | `bytes` de saída já mostrados | Não |
| `terminal.leave` | `{}` | Não |
| `terminal.close` | `{}` | Não |
| `sound.watch`, `apps.watch` | `active`: avisar ou não a cada mudança | Não |
| `sound.volume` | `level`, de 0 a 1 | Não |
| `sound.mute` | `muted` | Não |
| `sound.media` | `key` (`previous`, `playPause`, `next`) | Não |
| `apps.list` | `{}` | Não |
| `apps.icon`, `apps.open`, `apps.quit` | `id`, até 255 bytes | Não |
| `files.folders` | `{}` | Não |
| `files.list`, `files.open` | `folder` (o `id` da pasta), `path` relativo a ela, até 1024 bytes | Não |
| `files.received` | `id` da transferência, `bytes` recebidos | Não |
| `files.cancel` | `{}` | Não |
| `system.act` | `action` (`brightnessUp`, `brightnessDown`, `lock`, `sleep`) | Não |

No duplo clique vão dois `click`, com `count` 1 e depois 2. Entre `drag` `start` e `end`, `input.mouse.move` e `input.mouse.point` arrastam. `key` é um caractere ou `escape`, `tab`, `space`, `return`, `backspace`, `delete`, `up`, `down`, `left`, `right`.

## Do Mac para o iPhone

| Tipo | Payload |
| --- | --- |
| `auth.challenge` | `nonce` |
| `pair.accepted` | `deviceId`, `token` |
| `auth.accepted` | `macName`, `capabilities` |
| `system.status` | `macName`, `battery` ou `null`, `wifi`, `uptimeSeconds`, `permissions` |
| `device.capabilities` | `capabilities`, quando muda no menu do Mac |
| `screen.format` | `codec`, `description` (avcC em base64url), `width`, `height`, `displayWidth` (largura do Mac em pontos) |
| `screen.stats` | `framesPerSecond`, `kilobitsPerSecond`, `delayMs`, `worstDelayMs`, a cada segundo com movimento |
| `terminal.opened` | `resumed`, `historyBytes` |
| `terminal.ended` | `reason` (`exited`, `closed`, `idle`, `moved`) |
| `sound.state` | `volume`, `isMuted`, `output`, `media` (`app`, `title`, `artist`, `isPlaying`). Falta o que não está disponível |
| `apps.running` | `apps` (`id`, `name`), `activeId` |
| `apps.installed` | `apps` |
| `apps.icon` | `png` em base64 |
| `files.folders` | `folders` (`id`, `name`) |
| `files.entries` | `entries` (`name`, `kind`, `size`, `modified`, `inCloud`), `isPartial` acima de 2000 itens |
| `files.opened` | `id`, `name`, `size`, `type` |
| `done` | `{}`, em resposta a `apps.open`, `apps.quit` e `system.act` |
| `control.state` | `state` e, conforme ele, `challenge`, `credentialId` ou `grant` |
| `heartbeat.pong` | `{}` |
| `error` | `code`, `message` |

Comandos `input.*` só têm resposta em caso de erro.

## Início da conexão

1. O Mac envia `auth.challenge` com 32 bytes aleatórios.
2. Aparelho pareado responde `auth.response` com `HMAC-SHA256(token, "remote-mac/v1/auth:" + nonce)`. Aparelho novo envia `pair.request` e recebe `pair.accepted`.
3. O Mac envia `auth.accepted`, `system.status` e `control.state`.

## Controle por Face ID

`control.state` chega ao conectar e a cada mudança. Binários em base64url.

| `state` | Significado | O iPhone pode enviar |
| --- | --- | --- |
| `unconfigured` | Sem passkey. O cadastro é autorizado no menu do Mac | Nada |
| `enrolling` | Cadastro autorizado, com `challenge` | `control.enroll` |
| `locked` | Falta confirmar, com `challenge` e `credentialId` | `control.unlock` |
| `unlocked` | Liberado, com `grant` | Comandos `input.*` e `control.lock` |

O `challenge` vale para uma conexão e uma tentativa. O `grant` fica só na memória do app e volta em `auth.response` para retomar o controle depois de uma queda. Comandos `input.*` sem liberação recebem `control_locked`. Resposta recusada recebe `control_denied`.

## Tela

Exige a permissão `screen.view`, o controle liberado e Gravação de Tela no Mac. Um novo `screen.start` substitui a transmissão anterior.

Os quadros são binários: 1 byte de tipo (`1`), 1 byte que vale `1` em quadro completo, 4 bytes com o número do quadro (big-endian) e o H.264. `screen.format` vem antes do primeiro.

O iPhone confirma cada quadro com `screen.shown`. Com 4 quadros sem confirmação o Mac para de codificar e guarda só a imagem mais nova. A taxa de dados cai quando o atraso cresce e volta a subir aos poucos.

## Terminal

Exige a permissão `terminal.shell` e o controle liberado. Há um shell por aparelho: `terminal.open` abre um ou volta ao que já existe. `terminal.leave` só para de receber. `terminal.close` encerra.

A saída é binária: 1 byte de tipo (`2`) e os bytes do shell. Os primeiros `historyBytes` depois de `terminal.opened` repetem o que já tinha aparecido, e o app não deve responder às perguntas contidas neles.

Com 128 KB sem confirmação em `terminal.shown`, o Mac para de ler e o comando espera. É o que mantém o Ctrl+C rápido numa rede ruim.

## Som, aplicativos e arquivos

Exigem, cada um, a sua permissão (`system.sound`, `system.apps`, `files.read`) e o controle liberado. `sound.media` exige também a permissão de controlar o Mac. `system.act` exige as mesmas condições de `input.keyboard.*`. Se o acesso acabar enquanto o Mac prepara uma resposta, chega `control_locked` no lugar dela.

Depois de `files.opened`, o arquivo vem em mensagens binárias: 1 byte de tipo (`3`), 4 bytes com o `id` (big-endian) e um pedaço de até 64 KB. Com 512 KB sem confirmação em `files.received`, o Mac espera. O iPhone confirma a cada 256 KB: um por pedaço passaria do limite de mensagens numa rede rápida. Há uma transferência por conexão: um novo `files.open` cancela a anterior. Se a leitura falhar no meio, chega um `error` com o `requestId` do `files.open`.

## Prazos e limites

| Regra | Valor |
| --- | --- |
| Tempo para autenticar | 10 s |
| Heartbeat do iPhone | a cada 5 s, resposta em até 4 s |
| Mac encerra conexão muda | 20 s |
| Autorização de cadastro do Face ID | 2 min |
| Controle sem uso | bloqueia em 10 min |
| Controle após queda | retoma em até 2 min |
| Reconexão | 0,5 s, dobrando até 10 s |
| Ritmo | 200 mensagens/s, rajada de 400 |
| Tamanho da mensagem | 16 KB |
| Conexões simultâneas | 8 |

## Erros

`auth_failed`, `revoked` e `rate_limited` encerram a conexão. Nos dois primeiros o iPhone apaga o pareamento. Os demais tratam de uma mensagem só: `invalid_message`, `unsupported_version`, `unknown_type`, `not_authenticated`, `pairing_unavailable`, `pairing_code_invalid`, `permission_denied`, `accessibility_required`, `control_locked`, `control_denied`, `key_unavailable`, `screen_recording_required`, `screen_unavailable`, `terminal_unavailable`, `app_unavailable`, `app_still_open`, `folder_denied`, `file_unavailable`, `file_too_large`, `action_failed`.

## Compatibilidade

Campos extras são ignorados. A PWA ignora tipos desconhecidos, e o Mac responde `unknown_type` sem desconectar. Mudança incompatível exige nova `version`.

Os exemplos em `packages/protocol/fixtures` são lidos pelos testes dos dois lados. Ao mudar uma mensagem, atualize o exemplo.
