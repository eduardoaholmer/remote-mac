# Guia de uso

## Todo dia

1. Abra o Remote Mac pelo ícone no iPhone.
2. Toque em **Liberar com Face ID**.
3. Use. Depois de 10 minutos parado, ele bloqueia sozinho.

| Quero | Onde |
| --- | --- |
| Ver a tela do Mac e tocar nela | Tela |
| Só mover o mouse | Trackpad |
| Escrever e usar atalhos | Teclado |
| Rodar comandos | Terminal |
| Volume e música | Início, Som |
| Abrir e fechar programas | Início, Aplicativos |
| Pegar um arquivo do Mac | Início, Arquivos |
| Brilho, bloquear ou suspender | Início, Ações |

## Ligar e desligar o que o iPhone pode fazer

No Mac, clique na setinha do Remote Mac na barra de menus. Cada item tem um botão: Mouse, Teclado, Tela, Som, Aplicativos, Arquivos e Terminal. As ações do Início usam o de Teclado.

Em **Pastas que o iPhone pode ver** você escolhe o que aparece em Arquivos. Começa com a pasta pessoal inteira. Para restringir, clique em **Tirar** ao lado dela. A Biblioteca e as pastas ocultas nunca aparecem.

## Antes de sair de casa

1. Mac na tomada e com a tampa aberta. Para deixar fechada, ligue antes **Funcionar com a tampa fechada** no menu do Remote Mac. Só vale na tomada. Deixe numa mesa, nunca numa mochila.
2. No menu do Remote Mac, **Manter acordado na tomada** ligado.
3. Tailscale ligado no Mac e no iPhone.
4. Desligue o Wi-Fi do iPhone e confira se o app conecta.

Não atualize o Remote Mac nem reinicie o Mac estando fora. Depois de reiniciar, o Mac só volta a aceitar conexão quando alguém digita a senha nele.

## Se não conectar

1. No iPhone, abra o Tailscale e veja se está conectado.
2. No Remote Mac, toque em **Tentar agora**.
3. Se continuar, feche e abra o app.
4. No Mac, veja se ele está acordado e se o menu do Remote Mac mostra algum aviso.

Com sinal fraco pode demorar. Na aba Tela, a qualidade **Leve** gasta menos.

## Se perder o iPhone

No menu do Remote Mac, clique em **Remover este iPhone**. O acesso acaba na hora.

## Remover tudo

1. No menu do Remote Mac, desligue **Funcionar com a tampa fechada** e **Abrir ao iniciar a sessão**, remova o iPhone e clique em **Encerrar Remote Mac**.
2. Apague o Remote Mac da pasta Aplicativos e a pasta `~/Library/Application Support/Remote Mac`.
3. No app Acesso às Chaves, apague o item **Remote Mac**.
4. No Terminal, `/Applications/Tailscale.app/Contents/MacOS/Tailscale serve reset` tira o endereço do ar. Se você publica outros serviços pelo Tailscale, eles também saem.
5. No iPhone, apague o ícone do app.
