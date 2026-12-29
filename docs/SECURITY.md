# Segurança

## Camadas

1. **Rede.** O agente escuta só em `127.0.0.1`. Nem o Wi-Fi de casa o alcança. De fora, só pelo Tailscale Serve, com HTTPS.
2. **Origem.** O WebSocket só aceita páginas do próprio app. Outro site aberto no navegador é recusado.
3. **Dispositivo.** Estar no Tailscale não basta: toda conexão prova que tem um token pareado.
4. **Permissão.** Cada comando confere, na hora, se aquele dispositivo pode executá-lo.

## Pareamento

O código tem 6 dígitos, dura 2 minutos, vale uma vez e queima após 5 erros. Só aparece na tela do Mac.

O token tem 256 bits aleatórios e trafega uma única vez, no pareamento. Depois disso o iPhone responde a um desafio novo a cada conexão, então uma resposta gravada não serve de novo.

## Onde ficam os segredos

- **Mac:** Keychain, item "Remote Mac", só neste Mac e só com a sessão desbloqueada.
- **iPhone:** `localStorage` da PWA, isolado por endereço. Quem tiver o iPhone desbloqueado tem o acesso. Se perder o aparelho, remova-o no menu do Mac: a conexão cai na hora.

## Funnel

O Tailscale Funnel abriria o endereço para a internet inteira. O agente detecta, avisa e não ativa a publicação. Também não substitui outro serviço já publicado no mesmo endereço. Se o Funnel for ligado depois, a conexão que chega por ele é recusada pela marca que o Tailscale coloca.

## Registro

Os eventos não incluem nomes, códigos nem tokens:

```sh
log show --last 1h --predicate 'subsystem == "app.remotemac.agent"'
```

## Permissões do macOS

Acessibilidade, para mouse e teclado. Gravação de Tela, só para ver a tela no iPhone: o menu só a pede depois que você liga Tela para um aparelho. No macOS 27.3 ela se chama Ignorar Proteção do Sistema e dos Apps. O nome da rede Wi-Fi não aparece porque exigiria Localização.

A assinatura local muda a cada build, e o macOS pede Acessibilidade e Keychain de novo. Um certificado gratuito "Apple Development" resolve: Xcode, Settings, Accounts, Manage Certificates. O script de build o usa automaticamente.

## Face ID

Controlar o Mac exige pareamento e Face ID. O iPhone guarda uma passkey, e o Mac só a chave pública, no Keychain.

- O Mac confere assinatura, desafio, origem, endereço e a marca de identidade confirmada (UV). O iOS pode confirmar com o código do iPhone, e o Mac não distingue os dois.
- O cadastro só é aceito por 2 minutos depois de autorizado no menu do Mac, e só para o aparelho escolhido.
- A liberação vive na memória dos dois lados. Copiar o token do pareamento não a retoma. Reiniciar o agente bloqueia tudo.
- Bloqueia após 10 minutos sem uso ou 2 minutos sem conexão, e na hora pelo menu do Mac ou pelo app.
- Mouse e teclado têm permissões separadas por aparelho, no menu do Mac. Aparelho pareado antes do teclado existir não o ganha sozinho.
- Queda, bloqueio ou perda de permissão soltam o botão do mouse que estiver segurado.
- Ver a tela tem permissão própria, desligada por padrão até em aparelhos novos, e exige o Face ID. Bloqueio, queda ou perda de permissão encerram a transmissão. Assistir sem tocar em nada não conta como uso: bloqueia em 10 minutos.
- A imagem não é gravada em nenhum dos lados. Os registros têm só números, como quadros por segundo e atraso.
- O texto digitado não é registrado pelo agente nem exibido depois de enviado.
- O contador de assinaturas não é usado: passkeys da Apple sempre enviam zero.

## Terminal

É um shell completo da sua conta. Quem o abre pode ler, apagar e instalar o que você pode.

- Desligado por padrão, até em aparelhos novos. Só o menu do Mac liga, por aparelho.
- Cada comando confere no Mac a permissão e o Face ID. Bloqueio tira o acesso na hora, mas não encerra o shell.
- Encerram o shell: 30 minutos sem uso, desligar a permissão, remover o aparelho, encerrar pelo app ou pelo menu do Mac.
- O shell não herda as permissões do Remote Mac nem as variáveis dele. Quem o abre é o Remote Mac Terminal, em `~/Library/Application Support/Remote Mac`. As permissões de pastas aparecem com esse nome em Ajustes do Sistema, Privacidade e Segurança, Arquivos e Pastas.
- O registro tem só abertura, retomada e encerramento com o motivo. O que se digita e o que aparece não são gravados pelo agente. O zsh mantém o próprio histórico em `~/.zsh_history`.
- A saída recente, até 256 KB, fica só na memória do agente, para quem reconecta. Some com o shell.
- Um comando deixado de propósito em segundo plano com `nohup` continua, como no app Terminal.
- A página aceita estilos embutidos, exigência do emulador de terminal. Scripts continuam restritos aos do app.

## Som e aplicativos

- Permissões próprias por aparelho. Aparelhos novos já as têm, como mouse e teclado. Os pareados antes da 0.7.0 não as ganham sozinhos.
- Exigem o Face ID.
- O iPhone manda o identificador do aplicativo, nunca um caminho. Só abre o que está nas pastas de aplicativos ou já está rodando.

Brilho, bloquear e suspender usam a permissão de Teclado: quem a tem já faz tudo isso por atalhos. Não há comando para desligar ou reiniciar.

## Arquivos

- Desligado por padrão, até em aparelhos novos, e exige o Face ID.
- Só leitura. O protocolo não tem mensagem para apagar, mover ou gravar.
- Só as pastas liberadas no menu do Mac. A lista começa com a pasta pessoal inteira, e dá para tirá-la. A Biblioteca (senhas, chaves, mensagens) e os itens ocultos continuam fechados, mesmo por atalho ou pelo caminho. O menu recusa pastas do sistema e o que está acima da pasta pessoal.
- O iPhone manda o caminho relativo à pasta. O agente resolve atalhos e confere se o resultado continua dentro dela. Depois de abrir, confere de novo pelo arquivo aberto. Itens ocultos não são listados nem abertos.
- Bloqueio, queda ou perda de permissão interrompem o envio e tiram o arquivo da tela.
- No iPhone o arquivo fica só na memória, até você tocar em salvar.
- Uma página HTML é mostrada como texto, sem executar. A página do app só aceita imagem e mídia vindas dele mesmo.
- O registro diz que um arquivo foi enviado, sem o nome.

## Tampa fechada

A opção instala um serviço que roda como administrador, o único do projeto. Por isso ele é mínimo: não abre rede, não recebe mensagens do agente nem do iPhone e só executa `/usr/bin/pmset` com argumentos fixos. O macOS pede a aprovação do dono do Mac. Desligar a opção o remove. Com ela ligada, o Mac inteiro deixa de repousar na tomada.

## Regras que não mudam

- A senha do Mac nunca é guardada no iPhone nem no agente, nem aparece em registros.
- Controlar o Mac exige Face ID conferido pelo agente, além do pareamento. O teclado já alcança um shell.
- A tela bloqueada do Mac não impede digitação nem comandos vindos do agente. Não conta como proteção.
