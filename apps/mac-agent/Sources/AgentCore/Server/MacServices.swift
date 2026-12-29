/// Tudo que o agente sabe fazer neste Mac. Nos testes, cada peça é trocada por uma de mentira.
@MainActor
package struct MacServices {
    let mouse: any MouseControlling
    let keyboard: any KeyboardControlling
    let screen: any ScreenSharing
    let shell: any ShellLaunching
    let sound: any SoundControlling
    let apps: any AppControlling
    let folders: SharedFolders
    let system: any SystemActing

    package init(
        mouse: any MouseControlling, keyboard: any KeyboardControlling, screen: any ScreenSharing, shell: any ShellLaunching,
        sound: any SoundControlling, apps: any AppControlling, folders: SharedFolders,
        system: any SystemActing
    ) {
        self.mouse = mouse
        self.keyboard = keyboard
        self.screen = screen
        self.shell = shell
        self.sound = sound
        self.apps = apps
        self.folders = folders
        self.system = system
    }
}
