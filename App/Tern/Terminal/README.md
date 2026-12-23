# Terminal

The emulator is SwiftTerm 1.99.6 from `Vendor/SwiftTerm`. The server controls everything that the emulator reads, so we treat all output as hostile. This list says what a server can try and where we stop it. Read it again before each update of SwiftTerm.

| Sequence | What it could do | What Tern does |
| --- | --- | --- |
| OSC 52 write | Put a command on the pasteboard | Off by default. If it is on: at most 1 MB, control characters removed, only while the terminal is visible, with a notice (`serverSetClipboard`) |
| OSC 52 read, OSC 5522 | Read or change the pasteboard | Always refused (`clipboardRead`, empty `kittyClipboardPolicy`). The refusal repeats the `id` of the question: at most 512 bytes of `[a-zA-Z0-9-_+.]` and never a line break, so it cannot run a command |
| `CSI 20 t`, `CSI 21 t` | Send the title back as typed text | SwiftTerm answers with an empty title |
| DECRQSS, XTGETTCAP | Send the question back as typed text | SwiftTerm does not repeat unknown questions |
| DECRQCRA | Read the screen with checksums | Off (`enableRectangularAreaChecksum`). SwiftTerm turns it **on** in debug builds |
| OSC 8 and detected links | Open an address that is not the visible text | A sheet shows the real address. Only `http` and `https`, no user name in the address (`LinkRequest`) |
| OSC 1337 `File=`, Sixel, Kitty graphics | Attack an image decoder, use memory, write a file | Off: all image limits are zero, and no file is ever written (`iTermContent` is empty) |
| OSC 9, 99, 777 | Show a false notification | Ignored |
| OSC 7, OSC 7501 | False folder or program state | Ignored |
| OSC 0, 1, 2 | Hidden characters in the title | The session cleans the title with `UntrustedText.singleLine` |
| BEL | Constant noise | At most one haptic tap each second |
| Thousands of joining characters | Use memory: each one stores the longer cluster again | At most 16 scalars in one cell (patch in `Vendor/SwiftTerm`) |
| Very long OSC | Use memory | 1 MB limit. The default is 65 MB |
| Many questions | Fill the memory with answers | `InputQueue` has a limit, and output has back-pressure |

`TerminalControllerTests` checks the most important lines with the real emulator.

## Input and pasteboard

- SwiftTerm copies to the shared pasteboard. `TernTerminalView.copy` replaces this. All copies use `LocalPasteboard`: only this iPhone, and only for ten minutes.
- `TernTerminalView.paste` replaces the paste of SwiftTerm. `PasteEncoder` removes ESC, so pasted text cannot end the brackets of bracketed paste.
- After a session ends, typed text goes nowhere. It must not go to the next shell.
- Corrections, predictions, smart punctuation and Writing Tools are off. Without corrections the system keyboard does not learn what the user types. `isSecureTextEntry` is not a solution, because it hides the keyboard from some input methods and shows password features.
- Keyboards from other companies can record text. The app delegate must refuse them. This view cannot do it.
- SwiftTerm can print typed text to the console if an environment variable is set. `TernTerminalView.init` turns this off.

## Known limits

- A program can learn the size, the colours and the version of the emulator. Many programs need this.
- With OSC 4, 10, 11 and 12 a program can change colours, so it can hide text in the terminal. Questions from Tern are never inside the terminal.
