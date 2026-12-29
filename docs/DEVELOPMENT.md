# Desenvolvimento

| Comando | O que faz |
| --- | --- |
| `npm run dev` | Servidor de desenvolvimento, visível na rede local |
| `npm run build` | Versão final em `apps/web/dist` |
| `npm run preview` | Serve a versão final, com service worker |
| `npm run check` | Tipos, lint, testes e build da PWA |
| `npm run agent:test` | Testes do agente |
| `npm run agent:build` | Monta `apps/mac-agent/dist/Remote Mac.app` com a PWA dentro |
| `npm run agent:install` | Monta e coloca em Aplicativos. O app precisa estar encerrado |
| `npm run agent:open` | Abre o app instalado |

## Testar no Mac

`npm run agent:install && npm run agent:open`, depois `http://localhost:8765` no navegador.

Para editar a PWA com recarga automática, encerre o app e abra-o aceitando o servidor de desenvolvimento:

```sh
REMOTE_MAC_DEV=1 "/Applications/Remote Mac.app/Contents/MacOS/RemoteMac"
npm run dev   # em outro terminal, abra http://localhost:5173
```

## Testar no iPhone

Pelo endereço `https` do Tailscale, como no README. O endereço da rede local (`npm run dev`) serve só para ver o visual: sem HTTPS o iOS não libera a criptografia da autenticação nem o uso offline.

## Diagnóstico

| Sintoma | O que verificar |
| --- | --- |
| "Não consegui falar com o Mac" | Mac acordado, Remote Mac aberto, Tailscale ligado nos dois. O menu do Remote Mac avisa se ele está desligado no Mac |
| Versão antiga no iPhone | Feche e abra o app com conexão. Desde a 0.5.1 ele se recarrega sozinho ao baixar a nova |
| "Permissão necessária" | Ignorar Proteção do Sistema e dos Apps (Acessibilidade antes do macOS 27.3). Se já estiver ligada, remova Remote Mac da lista e adicione de novo |
| "Ligue Teclado para este iPhone" | No menu do Mac, ligue Teclado no aparelho. Os pareados antes da versão 0.3 começam sem ele |
| "Ligue Som para este iPhone" | No menu do Mac, ligue Som, Aplicativos ou Arquivos. Os pareados antes da 0.7.0 começam sem eles |
| "O Mac não liberou esta pasta" | Em Privacidade e Segurança, Arquivos e Pastas, ligue a pasta para o Remote Mac |
| Pareamento sumiu ao instalar | O app da Tela de Início não compartilha dados com o Safari. Pareie dentro do app |
| "Servidor parado" no menu | Portas 8765 ou 8766 ocupadas: `lsof -nP -iTCP:8765 -sTCP:LISTEN` |

Números de cada transmissão, depois de encerrada:

```sh
/usr/bin/log show --last 1h --predicate 'subsystem == "app.remotemac.agent" AND category == "screen"'
```

## Ícones

`public/icon.svg` é a origem. Os PNGs foram gerados a partir dele e precisam ser refeitos se ele mudar.

## Dependências

`npm audit` aponta 4 avisos moderados em `glob` e `minimatch`, usados pelo `workbox-build` para gerar o service worker. Só rodam no build. `npm audit --omit=dev` não aponta nada. A correção sugerida rebaixa o `vite-plugin-pwa`, por isso não foi aplicada.

## Swift

Se o `xcode-select` apontar para as Command Line Tools, use o Xcode sem mudar a configuração do sistema:

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
```
