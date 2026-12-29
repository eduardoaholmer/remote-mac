# Arquitetura

## Visão geral

```
iPhone (PWA) ── https / wss ──> Tailscale Serve ──> 127.0.0.1:8765  arquivos da PWA
                                                └─> 127.0.0.1:8766  WebSocket
                                                        agente Swift ──> cursor, estado do Mac
```

| Pasta | Conteúdo |
| --- | --- |
| `packages/protocol` | Tipos, validação e exemplos compartilhados pelos testes dos dois lados |
| `apps/web` | PWA |
| `apps/mac-agent/Sources/AgentCore` | Agente sem interface, testável |
| `apps/mac-agent/Sources/App` | Barra de menus |
| `apps/mac-agent/Sources/Terminal` | Abre o shell com nome e assinatura próprios |
| `apps/mac-agent/Sources/Lid` | Serviço opcional que impede o repouso com a tampa fechada |

### PWA

`RemoteClient` cuida de conexão, autenticação, reconexão e envio. Não conhece React: publica um retrato do estado em `stores/connection.ts`, que a interface lê.

O movimento é somado por quadro da tela. Se a rede atrasa, os deltas acumulam em vez de formar fila.

### Agente

- `WebSocketServer` lida com a rede e entrega bytes a `ClientSession`.
- `ClientSession` tem as regras de uma conexão. Não conhece rede, por isso é testada diretamente.
- `Agent` guarda dispositivos, código de pareamento e sessões.
- `MouseController`, `KeyboardController`, `StatusProvider` e `KeychainStore` falam com o macOS. Nos testes são substituídos.

### Tela

`ScreenPipeline` captura com ScreenCaptureKit, codifica em H.264 pelo chip (`VideoEncoder`) e controla o ritmo. Quando a tela para, reenvia a mesma imagem algumas vezes para o texto ganhar nitidez. `BitrateController` ajusta a taxa de dados pelo atraso.

No iPhone, `ScreenPlayer` decodifica com WebCodecs e `ScreenCanvas` desenha, com zoom e deslocamento calculados em `viewport.ts`. Os quadros não passam pelo estado do React.

`ScreenGestures` transforma toques sobre a imagem em gestos. Diferente do trackpad, o toque vale pelo lugar: o ponto vai como fração da tela, e o Mac o converte.

| Gesto na aba Tela | Efeito |
| --- | --- |
| Tocar, tocar duas vezes | Clique, duplo clique no ponto |
| Segurar e soltar, ou tocar com dois dedos | Clique direito |
| Segurar e deslizar | Arrasta |
| Dois dedos no mesmo sentido | Rola |
| Pinça, um dedo | Zoom e deslocamento só da imagem |

## Intenções

### Terminal

`PseudoTerminal` abre o shell da conta num pseudoterminal, por meio do `RemoteMacTerminal` (`Sources/Terminal`), que dá ao macOS um nome para os pedidos de acesso. `TerminalSession` guarda o shell e a saída recente, e pertence ao `Agent`, não à conexão: por isso uma queda não interrompe o comando. A `ClientSession` só dá acesso.

No iPhone, o xterm.js interpreta e desenha. É a única dependência de peso da PWA, porque emular um terminal inteiro não se justifica aqui, e só carrega ao abrir a aba. `connectField` traduz o teclado do iOS em teclas, sem guardar o que foi digitado.

### Som, aplicativos e arquivos

`MacServices` reúne tudo que o agente sabe fazer no Mac, e nos testes cada peça é trocada. `SoundController` usa Core Audio e as teclas de mídia. `AppCatalog` usa NSWorkspace. `SystemActions` cuida de brilho, bloqueio e suspensão. `FileReader` lista e abre, sempre fora da fila principal, porque o disco, o iCloud ou um aviso de permissão podem demorar. `FileTransfer` envia em pedaços, no ritmo que o iPhone confirma.

No iPhone, `RemoteClient.request` casa cada resposta com o pedido pelo `requestId`, e `download` junta os pedaços num `File`. `AccessGate` mostra o conteúdo só com o acesso liberado. As três telas abrem a partir do Início: a barra de abas já está cheia.

### Trackpad

O trackpad produz intenções (`TrackpadIntent`: `move`, `scroll`, `click`, `drag`), que a tela repassa ao `RemoteClient`. O movimento acumulado vai sempre antes do clique, para ele cair onde o cursor parou.

`GestureRecognizer` transforma toques em `TrackpadIntent`. É uma máquina de estados sem DOM e sem relógio, por isso cada gesto é testado com tempos exatos. `SurfaceRenderer` desenha a superfície a partir das mesmas intenções.

| Gesto | Intenção |
| --- | --- |
| Deslizar um dedo | `move` |
| Tocar | `click` esquerdo |
| Tocar duas vezes | `click` com `count: 1`, depois `count: 2` |
| Tocar com dois dedos | `click` direito |
| Deslizar dois dedos | `scroll` |
| Tocar e deslizar em seguida | `drag` |
| Segurar "Clique" e deslizar outro dedo | `drag` até soltar o botão |

O primeiro toque clica na hora, sem esperar para saber se virá outro. Evita atraso em todo clique.

## Decisões

- **TypeScript 6.0, não 7.** O `typescript-eslint` 8.77 exige versão abaixo de 6.1.
- **Abas com `replaceState`.** Com histórico, o gesto de voltar do iOS trocaria de tela no meio de um movimento.
- **Texto digitado só em memória.** Pode ser senha.

- **Duas portas em vez de uma.** O WebSocket do Network.framework não divide porta com arquivos. O Tailscale Serve junta as duas no mesmo endereço.
- **Recusa de origem.** O Network.framework marca como pronta até a conexão recusada. O servidor confere o cabeçalho de aceite antes de abrir sessão.
- **Sem dependências no agente.** Só frameworks da Apple.
