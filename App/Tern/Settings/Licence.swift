/// The open source software in the app.
nonisolated struct Licence: Identifiable, Sendable {
    let name: String
    let kind: String
    let notice: String
    let address: String

    var id: String { name }

    static let all = [
        Licence(
            name: "SwiftTerm", kind: "MIT", notice: mit(swiftTermOwners),
            address: "https://github.com/migueldeicaza/SwiftTerm"
        ),
        Licence(
            name: "swift-nio-ssh", kind: "Apache 2.0",
            notice: apache("Apple Inc. and the SwiftNIO project authors") + " Tern uses a modified version.",
            address: "https://github.com/apple/swift-nio-ssh"
        ),
        Licence(
            name: "swift-nio", kind: "Apache 2.0", notice: apache("Apple Inc. and the SwiftNIO project authors"),
            address: "https://github.com/apple/swift-nio"
        ),
        Licence(
            name: "swift-crypto", kind: "Apache 2.0", notice: apache("Apple Inc. and the SwiftCrypto project authors"),
            address: "https://github.com/apple/swift-crypto"
        ),
        Licence(
            name: "bcrypt_pbkdf", kind: "ISC and BSD",
            notice: """
                bcrypt_pbkdf: Copyright (c) 2013 Ted Unangst

                Permission to use, copy, modify, and distribute this software for any purpose with or without fee is \
                hereby granted, provided that the above copyright notice and this permission notice appear in all \
                copies.

                Blowfish: Copyright 1997 Niels Provos. All rights reserved.

                Redistribution and use in source and binary forms, with or without modification, are permitted \
                provided that the following conditions are met: 1. Redistributions of source code must retain the \
                above copyright notice, this list of conditions and the following disclaimer. 2. Redistributions in \
                binary form must reproduce the above copyright notice, this list of conditions and the following \
                disclaimer in the documentation and/or other materials provided with the distribution. 3. The name \
                of the author may not be used to endorse or promote products derived from this software without \
                specific prior written permission.

                This software is provided “as is”. The authors disclaim all warranties, including the implied \
                warranties of merchantability and fitness for a particular purpose. In no event shall the authors be \
                liable for any direct, indirect, incidental, special, exemplary or consequential damages, or any \
                damages whatsoever, arising out of the use or performance of this software.
                """,
            address: "https://www.openbsd.org"
        ),
    ]

    private static let swiftTermOwners = """
        2019-2026 Miguel de Icaza, 2017-2019 The xterm.js authors, 2014-2016 SourceLair Private Company, 2012-2013 \
        Christopher Jeffrey, 2016 Ryan L McIntyre
        """

    private static func apache(_ owner: String) -> String {
        "Copyright \(owner). Licensed under the Apache License, Version 2.0. The full text is at "
            + "https://www.apache.org/licenses/LICENSE-2.0."
    }

    private static func mit(_ owner: String) -> String {
        """
        Copyright (c) \(owner).

        Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated \
        documentation files (the “Software”), to deal in the Software without restriction, including without \
        limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the \
        Software, and to permit persons to whom the Software is furnished to do so, subject to the following \
        conditions:

        The above copyright notice and this permission notice shall be included in all copies or substantial portions \
        of the Software.

        The Software is provided “as is”, without warranty of any kind, express or implied, including but not limited \
        to the warranties of merchantability, fitness for a particular purpose and noninfringement. In no event shall \
        the authors or copyright holders be liable for any claim, damages or other liability, whether in an action of \
        contract, tort or otherwise, arising from, out of or in connection with the Software or the use or other \
        dealings in the Software.
        """
    }
}
