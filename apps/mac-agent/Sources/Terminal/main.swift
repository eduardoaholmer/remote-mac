import Darwin

// Abre o shell e espera por ele. Existe para o macOS saber quem está pedindo acesso às pastas:
// sem um programa com nome e assinatura próprios no meio, ele nega sem perguntar.
// Uso: RemoteMacTerminal <pseudoterminal> <shell>

guard CommandLine.arguments.count == 3 else { exit(64) }
// Fechar o terminal é assunto do shell. Este processo só sai depois dele.
signal(SIGHUP, SIG_IGN)

/// Só quem abre o terminal sem ter outro vira dono dele, e sem dono o Ctrl+C não funciona.
/// O bash faz essa abertura e dá lugar ao shell da conta, no mesmo processo.
let bootstrap = #"cd; exec <>"$0" >&0 2>&0; exec -a "-${1##*/}" "$1""#
let arguments = ["bash", "--noprofile", "--norc", "-c", bootstrap] + CommandLine.arguments.dropFirst()

var attributes: posix_spawnattr_t?
posix_spawnattr_init(&attributes)
var defaults = sigset_t(), unblocked = sigset_t()
sigfillset(&defaults)
sigdelset(&defaults, SIGKILL)
sigdelset(&defaults, SIGSTOP)
sigemptyset(&unblocked)
posix_spawnattr_setsigdefault(&attributes, &defaults)
posix_spawnattr_setsigmask(&attributes, &unblocked)
let flags = POSIX_SPAWN_SETSID | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK
posix_spawnattr_setflags(&attributes, Int16(flags))

var shell: pid_t = 0
let values: [UnsafeMutablePointer<CChar>?] = arguments.map { $0.withCString { strdup($0) } } + [nil]
guard posix_spawn(&shell, "/bin/bash", nil, &attributes, values, environ) == 0 else { exit(71) }
var status: Int32 = 0
while waitpid(shell, &status, 0) < 0, errno == EINTR {}
