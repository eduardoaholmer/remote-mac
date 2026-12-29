# Remote Mac

Your Mac. Under your control.

Controle remoto pessoal do macOS pelo iPhone, como aplicação web instalável.

> [!WARNING]
> Este app dá controle remoto de um Mac: tela, mouse, teclado, arquivos e, se você ligar, um terminal com os poderes da sua conta. É um projeto pessoal, sem auditoria de segurança independente e sem garantia. Leia [Segurança](docs/SECURITY.md) antes de instalar e nunca o publique na internet aberta.

## O que faz

O iPhone pareia com o Mac, mostra o estado real dele e, liberado por Face ID, mostra a tela do Mac e controla mouse e teclado, tocando direto na imagem ou pelo trackpad. Também abre um terminal completo, desligado até você ligar para aquele iPhone no menu do Mac.

No Início ficam Som (volume, mudo e música), Aplicativos (ver, abrir e fechar) e Arquivos (ver e copiar, só das pastas que você libera no menu do Mac), além de brilho, bloquear e suspender.

O objetivo é usar o Mac de fora de casa, por 4G/5G. O caminho é sempre o Tailscale, uma rede privada entre os seus aparelhos.

## Limites conhecidos

- Usado em um Mac e um iPhone só. Outras combinações não foram testadas.
- Ainda não testado de ponta a ponta: suspender o Mac pelo iPhone, uso prolongado com a tampa fechada, e terminal e arquivos por 4G/5G.
- Depois de reiniciar, o Mac só volta a aceitar conexão quando alguém digita a senha nele.
- A interface e a documentação estão em português.

## Instalar

Requer macOS 26 ou mais novo, Node 22.12 ou mais novo, Xcode e um iPhone com Safari.

```sh
npm install
npm run agent:install
npm run agent:open
```

1. Em Ajustes do Sistema, Privacidade e Segurança, **Ignorar Proteção do Sistema e dos Apps**, clique em **+** e adicione **Remote Mac**, na pasta Aplicativos. Antes do macOS 27.3, essa lista se chama Acessibilidade.
2. Instale o [Tailscale](https://tailscale.com/download) no Mac e no iPhone, com a mesma conta.
3. Na [página DNS do Tailscale](https://login.tailscale.com/admin/dns), ligue **MagicDNS** e **HTTPS Certificates**.
4. No menu do Remote Mac, clique em **Ativar acesso**. Aparece um endereço `https` com QR code.
5. No iPhone, abra o endereço no Safari e, em Compartilhar, escolha **Adicionar à Tela de Início**.
6. Abra o app pelo ícone. No Mac, clique em **Parear um iPhone** e digite o código no app.
7. No menu do Mac, clique em **Cadastrar Face ID** e conclua no iPhone.
8. Para usar de longe, ligue no menu **Abrir ao iniciar a sessão** e **Manter acordado na tomada**. Deixe a tampa aberta.

## Documentação

- [Guia de uso](docs/GUIA.md)
- [Arquitetura](docs/ARCHITECTURE.md)
- [Protocolo](docs/PROTOCOL.md)
- [Segurança](docs/SECURITY.md)
- [Desenvolvimento](docs/DEVELOPMENT.md)

## Licença

[MIT](LICENSE). Projeto independente, sem ligação com a Apple nem com a Tailscale.
