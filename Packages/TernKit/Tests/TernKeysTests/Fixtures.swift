import TernCore
import Testing

@testable import TernKeys

// Key files made with ssh-keygen (OpenSSH 10.6) and OpenSSL 3.0, for tests only. No server trusts these keys.
// The encrypted OpenSSH files use 2 rounds (`ssh-keygen -a 2`) to make the tests fast.

struct KeyFixture: Sendable, CustomTestStringConvertible {
    static let passphrase = "correct horse é"

    let name: String
    let kind: KeyRecord.Kind
    let isEncrypted: Bool
    let comment: String
    let publicKey: String
    /// From `ssh-keygen -lf`.
    let fingerprint: String
    let text: String

    var testDescription: String { name }
    var passphrase: String? { isEncrypted ? Self.passphrase : nil }
}

struct RefusedFixture: Sendable, CustomTestStringConvertible {
    let name: String
    let error: KeyImportError
    let text: String

    var testDescription: String { name }
}

extension KeyFixture {
    static let all: [KeyFixture] = [
        KeyFixture(
            name: "ed25519_plain", kind: .ed25519, isEncrypted: false, comment: "test-only ed25519",
            publicKey: """
                ssh-ed25519 \
                AAAAC3NzaC1lZDI1NTE5AAAAIBFxLcT7FdVtDrXgigshcDz8XyBR65yprSdYvKR5AdMG
                """,
            fingerprint: "SHA256:gxXc97JqURoHn0k2qmFOyS8ZDnMS7Tm1zemyHTJug58",
            text: """
                -----BEGIN OPENSSH PRIVATE KEY-----
                b3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQAAAAAAAAABAAAAMwAAAAtzc2gtZW
                QyNTUxOQAAACARcS3E+xXVbQ614IoLIXA8/F8gUeucqa0nWLykeQHTBgAAAJjOUG3WzlBt
                1gAAAAtzc2gtZWQyNTUxOQAAACARcS3E+xXVbQ614IoLIXA8/F8gUeucqa0nWLykeQHTBg
                AAAEC/XXq/vrBw55P0n3Z3syDY3fHP9tQuCecnRFx7zpouPRFxLcT7FdVtDrXgigshcDz8
                XyBR65yprSdYvKR5AdMGAAAAEXRlc3Qtb25seSBlZDI1NTE5AQIDBA==
                -----END OPENSSH PRIVATE KEY-----
                """
        ),
        KeyFixture(
            name: "ed25519_ctr", kind: .ed25519, isEncrypted: true, comment: "test-only ed25519",
            publicKey: """
                ssh-ed25519 \
                AAAAC3NzaC1lZDI1NTE5AAAAIEU+R7Xq6auQIo73JdxcTxu6FIJEKr+pV4ZWJh/wmuys
                """,
            fingerprint: "SHA256:bC98utEjIRgLw6YqgMV2AzyQND/h+QWVHEhC8Ft0fsc",
            text: """
                -----BEGIN OPENSSH PRIVATE KEY-----
                b3BlbnNzaC1rZXktdjEAAAAACmFlczI1Ni1jdHIAAAAGYmNyeXB0AAAAGAAAABAXSCIixA
                Ap3w8bKkTrN+GzAAAAAgAAAAEAAAAzAAAAC3NzaC1lZDI1NTE5AAAAIEU+R7Xq6auQIo73
                JdxcTxu6FIJEKr+pV4ZWJh/wmuysAAAAoG+dcAMOIbrbgAiPwmNpjaXpebkK6FtbZs0dOi
                iPFbxKK3f4Y5eVDLEICCuvuVOOhozviMZ7XuPx1CVyMRqEH52zpQIn1Dw3wVdTGxOzgymc
                7o6iRLkfgTq88WNWzuz3ligHLCzGabJY2fAQGq6fGujUuAJrf0Ggyz8AJcBounpEFiqmUx
                ndJrQjAnD84t+l3Z/r6E3znCmGMrkS/82alyk=
                -----END OPENSSH PRIVATE KEY-----
                """
        ),
        KeyFixture(
            name: "ed25519_gcm", kind: .ed25519, isEncrypted: true, comment: "test-only gcm",
            publicKey: """
                ssh-ed25519 \
                AAAAC3NzaC1lZDI1NTE5AAAAICxoZoZm1z9UBosFwR+shrNY39XNBEEywNA+OCKWyjHo
                """,
            fingerprint: "SHA256:/I6afwM7aWAJ0AA8NH9QXcjt4l78cH7THhxrMEcAU2Q",
            text: """
                -----BEGIN OPENSSH PRIVATE KEY-----
                b3BlbnNzaC1rZXktdjEAAAAAFmFlczI1Ni1nY21Ab3BlbnNzaC5jb20AAAAGYmNyeXB0AA
                AAGAAAABBYaw0aZLyECa0kivaQgZfoAAAAAgAAAAEAAAAzAAAAC3NzaC1lZDI1NTE5AAAA
                ICxoZoZm1z9UBosFwR+shrNY39XNBEEywNA+OCKWyjHoAAAAkJsgfqSoN0JotcRykJIXHH
                W9ev8R5V8mC7k/GDbfn+hmgV2HEyj0gIe33QAA42Fac+dB/4lkpvgCEC0kydyEKGzD6qyk
                JIxsv1Mm79QOqi09d71qT24Bj1kf5KSUdHuVp5DG+EKCJTM8wOGlGbwj4e07aCxb67V42O
                zXyGVEmNmYQEpPSw9azGS4UzArmUkLEDGOLqVqL6k1QDMs47L/Isc=
                -----END OPENSSH PRIVATE KEY-----
                """
        ),
        KeyFixture(
            name: "ecdsa_256_plain", kind: .ecdsaP256, isEncrypted: false, comment: "test-only ecdsa_256",
            publicKey: """
                ecdsa-sha2-nistp256 \
                AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBBPxe7kJRk+Ip+msAaU2QvVJL1GgB7FmzdZ6PwS6Kki488RqWbapPs/y/aY8BCJngaTTIe4mwjLkIpjGOsxSAh0=
                """,
            fingerprint: "SHA256:zIcqUJaa2k1kO2sFeaoU3ZzhGIWbqV9m2iwJKSjCASA",
            text: """
                -----BEGIN OPENSSH PRIVATE KEY-----
                b3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQAAAAAAAAABAAAAaAAAABNlY2RzYS
                1zaGEyLW5pc3RwMjU2AAAACG5pc3RwMjU2AAAAQQQT8Xu5CUZPiKfprAGlNkL1SS9RoAex
                Zs3Wej8EuipIuPPEalm2qT7P8v2mPAQiZ4Gk0yHuJsIy5CKYxjrMUgIdAAAAsPowrZD6MK
                2QAAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBBPxe7kJRk+Ip+ms
                AaU2QvVJL1GgB7FmzdZ6PwS6Kki488RqWbapPs/y/aY8BCJngaTTIe4mwjLkIpjGOsxSAh
                0AAAAhAOHPS5WeEQA9jobx/gaNQzPTTVXwBTI3kR/HIuYZXMDUAAAAE3Rlc3Qtb25seSBl
                Y2RzYV8yNTYBAgME
                -----END OPENSSH PRIVATE KEY-----
                """
        ),
        KeyFixture(
            name: "ecdsa_256_ctr", kind: .ecdsaP256, isEncrypted: true, comment: "test-only ecdsa_256",
            publicKey: """
                ecdsa-sha2-nistp256 \
                AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBJY/Psf8/gf8Xw6lK92H16EXK2zFTUL8ksoCetB2/oH8hZyRSDpOlLsv905Y9LIIMd6EgGr+TchgCq70LBb+h3U=
                """,
            fingerprint: "SHA256:gopeRoKrUknEtLJVqttuY/unfhUoJAoEcIqj901Is/Q",
            text: """
                -----BEGIN OPENSSH PRIVATE KEY-----
                b3BlbnNzaC1rZXktdjEAAAAACmFlczI1Ni1jdHIAAAAGYmNyeXB0AAAAGAAAABAV5EfhpT
                DOhM/kgszUny58AAAAAgAAAAEAAABoAAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlz
                dHAyNTYAAABBBJY/Psf8/gf8Xw6lK92H16EXK2zFTUL8ksoCetB2/oH8hZyRSDpOlLsv90
                5Y9LIIMd6EgGr+TchgCq70LBb+h3UAAACwILit1mVB0Cgl32gjoKcqQniI7ZnqaWvkdJnj
                osDN/EldxeBS7jr8gkK3kZ07Vc/o4AK/wUbgMZ5WLqXf4rjyKr8RGZi+nObcS6ElMMKABY
                DV9acNlHei+25pw6Lz+sRUuZItr/IJH7IP8YfTBkq86vm24PyXBIxuXBLaSSXuvQqtwlHm
                ipo+N2pXL7QjJVnw0PmqgJLemt6DeJFaW5JC4RRBOno9ae8iYHsX9T4Nmkk=
                -----END OPENSSH PRIVATE KEY-----
                """
        ),
        KeyFixture(
            name: "ecdsa_384_plain", kind: .ecdsaP384, isEncrypted: false, comment: "test-only ecdsa_384",
            publicKey: """
                ecdsa-sha2-nistp384 \
                AAAAE2VjZHNhLXNoYTItbmlzdHAzODQAAAAIbmlzdHAzODQAAABhBKGPgcOrRbiyJLXVBPGQDw0WZbWp8kpeC7CAnFT3LzOgmtqoABsPqH5em5Mp/QsT8tRmCq+WZfhg/6kNW/oAT2RcPJUot/mKqk65lFb/8/YDeW6lNfctx42+Vk+n6Z9x3Q==
                """,
            fingerprint: "SHA256:3ymCsuvhgG87p3QsntsWNKAW/et3DMcmDU4lSyyuztQ",
            text: """
                -----BEGIN OPENSSH PRIVATE KEY-----
                b3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQAAAAAAAAABAAAAiAAAABNlY2RzYS
                1zaGEyLW5pc3RwMzg0AAAACG5pc3RwMzg0AAAAYQShj4HDq0W4siS11QTxkA8NFmW1qfJK
                XguwgJxU9y8zoJraqAAbD6h+XpuTKf0LE/LUZgqvlmX4YP+pDVv6AE9kXDyVKLf5iqpOuZ
                RW//P2A3lupTX3LceNvlZPp+mfcd0AAADg165DKteuQyoAAAATZWNkc2Etc2hhMi1uaXN0
                cDM4NAAAAAhuaXN0cDM4NAAAAGEEoY+Bw6tFuLIktdUE8ZAPDRZltanySl4LsICcVPcvM6
                Ca2qgAGw+ofl6bkyn9CxPy1GYKr5Zl+GD/qQ1b+gBPZFw8lSi3+YqqTrmUVv/z9gN5bqU1
                9y3Hjb5WT6fpn3HdAAAAMQCj0rgiLpF/Qv7z43RGez7kfJ0UUyppKutzIROUCViuyWBX6E
                kISQgplny0DwH9a7kAAAATdGVzdC1vbmx5IGVjZHNhXzM4NAECAwQ=
                -----END OPENSSH PRIVATE KEY-----
                """
        ),
        KeyFixture(
            name: "ecdsa_384_ctr", kind: .ecdsaP384, isEncrypted: true, comment: "test-only ecdsa_384",
            publicKey: """
                ecdsa-sha2-nistp384 \
                AAAAE2VjZHNhLXNoYTItbmlzdHAzODQAAAAIbmlzdHAzODQAAABhBD6CIiYB8PaMOG3T6wymIXkkOxHqJtedMEyYO+9tsfsTRRHOSUtehG2U62V5VpKnTmmc2U0kztr9E6osmfCMZhMo0Kk7ljiKPrzDNcnk1XwSwPVZEQ5qhh8cZ+Ch0oevrg==
                """,
            fingerprint: "SHA256:CoOjIssCC9X5ZQgX/MgQw5iTUHPaRGt4xbq8MD3tpu8",
            text: """
                -----BEGIN OPENSSH PRIVATE KEY-----
                b3BlbnNzaC1rZXktdjEAAAAACmFlczI1Ni1jdHIAAAAGYmNyeXB0AAAAGAAAABDcsFoISi
                7fo69q6znn1hbRAAAAAgAAAAEAAACIAAAAE2VjZHNhLXNoYTItbmlzdHAzODQAAAAIbmlz
                dHAzODQAAABhBD6CIiYB8PaMOG3T6wymIXkkOxHqJtedMEyYO+9tsfsTRRHOSUtehG2U62
                V5VpKnTmmc2U0kztr9E6osmfCMZhMo0Kk7ljiKPrzDNcnk1XwSwPVZEQ5qhh8cZ+Ch0oev
                rgAAAOClMbt3YHOa6Gxtz6SYvwmtFinmHHVs/x/yHueJ6bs25v2Ft0pph57i2rcLjbDIS+
                SRtfFpj2QdQHEMF1osFq1WkrDdgasl4pW3XfBl6JFbm570icq3Pe6l58hQ6DjC0I3VMGjF
                yIK8hEIZWa18fOg7QOEmUHY1mR1xqG5Ialga3iiNCPoRfNS0BREVGStfS4jU4OonkodYBD
                XShuwwM4c5hW04xj4F8r3AqCpFKlvAG/HNsgAMIZExUX0VWSLAK+WniNl+AmdTdp3RSYYP
                M2sbniM17STRqXQYGQirYKfYsw==
                -----END OPENSSH PRIVATE KEY-----
                """
        ),
        KeyFixture(
            name: "ecdsa_521_plain", kind: .ecdsaP521, isEncrypted: false, comment: "test-only ecdsa_521",
            publicKey: """
                ecdsa-sha2-nistp521 \
                AAAAE2VjZHNhLXNoYTItbmlzdHA1MjEAAAAIbmlzdHA1MjEAAACFBADHL6GqDq58CgI3RG4zqVShtZeMIj/Y9RTrRLGjUeofByLQzlcqXODngydHNiKibie3+SMCuyrG70QVxNjPFfwKwgH0aFOiDqj3e1jXZviwT1tJmfFlJNEAwL/W+FJSs1GQBV0bqWTTjf/5a2FkBW8plHGBpCFW8oXvYwyIdGWL4pPaJA==
                """,
            fingerprint: "SHA256:e/kFtZk3uNOLCkEticsalHzqW9dj/MDOhb0nd+rG5h8",
            text: """
                -----BEGIN OPENSSH PRIVATE KEY-----
                b3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQAAAAAAAAABAAAArAAAABNlY2RzYS
                1zaGEyLW5pc3RwNTIxAAAACG5pc3RwNTIxAAAAhQQAxy+hqg6ufAoCN0RuM6lUobWXjCI/
                2PUU60Sxo1HqHwci0M5XKlzg54MnRzYiom4nt/kjArsqxu9EFcTYzxX8CsIB9GhTog6o93
                tY12b4sE9bSZnxZSTRAMC/1vhSUrNRkAVdG6lk043/+WthZAVvKZRxgaQhVvKF72MMiHRl
                i+KT2iQAAAEYj1SHYY9Uh2EAAAATZWNkc2Etc2hhMi1uaXN0cDUyMQAAAAhuaXN0cDUyMQ
                AAAIUEAMcvoaoOrnwKAjdEbjOpVKG1l4wiP9j1FOtEsaNR6h8HItDOVypc4OeDJ0c2IqJu
                J7f5IwK7KsbvRBXE2M8V/ArCAfRoU6IOqPd7WNdm+LBPW0mZ8WUk0QDAv9b4UlKzUZAFXR
                upZNON//lrYWQFbymUcYGkIVbyhe9jDIh0ZYvik9okAAAAQgFmYDYu7NHFVMQaUfeFSXpB
                OAxmHYKcJtS6RcXR5ZXHlJpzRm2+KJvkJZOBRb81BTKDHv4rXvivIix7cnPJLkZbjwAAAB
                N0ZXN0LW9ubHkgZWNkc2FfNTIxAQIDBAUGBw==
                -----END OPENSSH PRIVATE KEY-----
                """
        ),
        KeyFixture(
            name: "ecdsa_521_ctr", kind: .ecdsaP521, isEncrypted: true, comment: "test-only ecdsa_521",
            publicKey: """
                ecdsa-sha2-nistp521 \
                AAAAE2VjZHNhLXNoYTItbmlzdHA1MjEAAAAIbmlzdHA1MjEAAACFBAEYYWPc2Hw8OJ5HwwPrKO6QJi7uIlQn5f2FfifuIrxPfXz7zOnY0w5TR7a2PV97IXFZ0B5SVfLcWgEQRLsp1uYjfQCEi/Pk9GkLPg1vTa8FgXUsRxt2/ZTZMa6YyGuD7ZjxMuNZHo02oagQdsRFL7MvTw7nO/z3kDeTEBXaYFOI1d+mHg==
                """,
            fingerprint: "SHA256:Pmn5GhXPyFV8EjH7j5U1hQTEdpWI9FTTT79MEiJgEAQ",
            text: """
                -----BEGIN OPENSSH PRIVATE KEY-----
                b3BlbnNzaC1rZXktdjEAAAAACmFlczI1Ni1jdHIAAAAGYmNyeXB0AAAAGAAAABAPDenOSl
                5mX8xnk8nE3mzdAAAAAgAAAAEAAACsAAAAE2VjZHNhLXNoYTItbmlzdHA1MjEAAAAIbmlz
                dHA1MjEAAACFBAEYYWPc2Hw8OJ5HwwPrKO6QJi7uIlQn5f2FfifuIrxPfXz7zOnY0w5TR7
                a2PV97IXFZ0B5SVfLcWgEQRLsp1uYjfQCEi/Pk9GkLPg1vTa8FgXUsRxt2/ZTZMa6YyGuD
                7ZjxMuNZHo02oagQdsRFL7MvTw7nO/z3kDeTEBXaYFOI1d+mHgAAASDwLk+qzrPZiVxuwa
                4zDnrdAJhoo6yrjjpDk3XiIfLn9Z01wD4DkwVpJlOTAxyc79IOAGldLUaDkKWaCzpstV+h
                39TPSSyufgC0pnw6NMnthsTX96hmqtlEsINWE3gPVF79CoQHJwDD6Zb9w171F1GLqsUT8Y
                7SNe9WBhAELKIav1bINpOH++0TAtnk7Bmxw09SNwKbynZKEL979iLQ9PqWQ0Hyv00PsHd+
                vjhpO+q21+jTrsb6BuZEfPNwwtazT/Lj23xIrpES749Qld6iP0FYyGhrXrEgzA2rCXHHpP
                iVel0w3cQsGoEe//gUh4J6WS0TYTg5jA+6WMOAu6YVaI4yqkE7pLZRJiISU4mZHR5anK7C
                CNiiMNlJh21K4Y2xBYA=
                -----END OPENSSH PRIVATE KEY-----
                """
        ),
        KeyFixture(
            name: "pkcs8_ed25519", kind: .ed25519, isEncrypted: false, comment: "",
            publicKey: """
                ssh-ed25519 \
                AAAAC3NzaC1lZDI1NTE5AAAAIPBIFYMNOjjgja38rZ85Hiw8SzXWs2KcdCtFxoRfi4WU
                """,
            fingerprint: "SHA256:nD9pOqhAdvRR5PP66PREICa5Ahkveala/qxFa7nBTIU",
            text: """
                -----BEGIN PRIVATE KEY-----
                MC4CAQAwBQYDK2VwBCIEIKeZ/ZljF9JqmHfZHtiM3iNbt4j8LOJ576T70XwyPsUC
                -----END PRIVATE KEY-----
                """
        ),
        KeyFixture(
            name: "pkcs8_p256", kind: .ecdsaP256, isEncrypted: false, comment: "",
            publicKey: """
                ecdsa-sha2-nistp256 \
                AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBACNVCeTcM3fITyeu01IpuLOsBRPDj9MEbkQUO1QEuuJgINVNzSjNFt+QIR5vv/llFjkrag2dROTO6hSX4hFacQ=
                """,
            fingerprint: "SHA256:HCqfOBDiDpJ16c7eXkb/MwZWa/LK1M5mut/2uMpcKNI",
            text: """
                -----BEGIN PRIVATE KEY-----
                MIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQgsW4ffEOT9rjNjhwv
                Z/roKjgA5Sq3tLL7nBLWe4io3c2hRANCAAQAjVQnk3DN3yE8nrtNSKbizrAUTw4/
                TBG5EFDtUBLriYCDVTc0ozRbfkCEeb7/5ZRY5K2oNnUTkzuoUl+IRWnE
                -----END PRIVATE KEY-----
                """
        ),
        KeyFixture(
            name: "pkcs8_p384", kind: .ecdsaP384, isEncrypted: false, comment: "",
            publicKey: """
                ecdsa-sha2-nistp384 \
                AAAAE2VjZHNhLXNoYTItbmlzdHAzODQAAAAIbmlzdHAzODQAAABhBD4WS/Q3lpPvMA4pJs5Z+A69pftlYRSAqxr17+EK0NZKRccuD95eOTrh/RMHPVp7qSHViIES/9eqFLJ+fMid8wPoLcKMLx7GK2WispeJ7CtXJsVlTjbuhwK+5FokK3uYCw==
                """,
            fingerprint: "SHA256:qEhsufjSpBHuRmCHxP9zLUMxc+y+WTavPw5C9dFq584",
            text: """
                -----BEGIN PRIVATE KEY-----
                MIG2AgEAMBAGByqGSM49AgEGBSuBBAAiBIGeMIGbAgEBBDD2W3v6NwXnqkoM0mkj
                gPpfNNqQg1ruP+Zl0ipvQK/KFi80J+org/rYfc/w8xOjNDahZANiAAQ+Fkv0N5aT
                7zAOKSbOWfgOvaX7ZWEUgKsa9e/hCtDWSkXHLg/eXjk64f0TBz1ae6kh1YiBEv/X
                qhSyfnzInfMD6C3CjC8exitlorKXiewrVybFZU427ocCvuRaJCt7mAs=
                -----END PRIVATE KEY-----
                """
        ),
        KeyFixture(
            name: "pkcs8_p521", kind: .ecdsaP521, isEncrypted: false, comment: "",
            publicKey: """
                ecdsa-sha2-nistp521 \
                AAAAE2VjZHNhLXNoYTItbmlzdHA1MjEAAAAIbmlzdHA1MjEAAACFBADqr/tFqwukG8TP973S2zDDqqk+ZMUoyGxnakYB8qCEU6pkYs12sSpkT5N/YwJcOs63u6eCa3VEApwSl6WPeNjB4gGENsCh0wOMnnZaR+qG6liQKaOOjebtLT94NA62TiXvdgM6YCshoRW2Pr+ZHqImNts+4jZNSouHc0is1/mK+2aybg==
                """,
            fingerprint: "SHA256:Ym2xy61PD7gQdxyUO4JqZmUolgv89n9YSigAH1Tg0HA",
            text: """
                -----BEGIN PRIVATE KEY-----
                MIHuAgEAMBAGByqGSM49AgEGBSuBBAAjBIHWMIHTAgEBBEIAk/S7nZ5gOZGFPvFI
                z/qVTmjk3wqBeGpaUUPRDczyWMUNCYuND4l/kCmAkXPF3v0V6E2yot8hxsl5l/iR
                WWYhsFyhgYkDgYYABADqr/tFqwukG8TP973S2zDDqqk+ZMUoyGxnakYB8qCEU6pk
                Ys12sSpkT5N/YwJcOs63u6eCa3VEApwSl6WPeNjB4gGENsCh0wOMnnZaR+qG6liQ
                KaOOjebtLT94NA62TiXvdgM6YCshoRW2Pr+ZHqImNts+4jZNSouHc0is1/mK+2ay
                bg==
                -----END PRIVATE KEY-----
                """
        ),
        KeyFixture(
            name: "sec1_p256", kind: .ecdsaP256, isEncrypted: false, comment: "",
            publicKey: """
                ecdsa-sha2-nistp256 \
                AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBGGg/8CJmul/gAMg7d5pygOCOmLQjHfsZX+SRH1CFw/m+oBxHnel0QPGbxNsyE7IbNnzB4hdXpA70eO/vKTFHwc=
                """,
            fingerprint: "SHA256:OpHQlS8oNRixnZTY1WQlAnXBsOWtQv42Qp1Ybn0DerI",
            text: """
                -----BEGIN EC PARAMETERS-----
                BggqhkjOPQMBBw==
                -----END EC PARAMETERS-----
                -----BEGIN EC PRIVATE KEY-----
                MHcCAQEEIH/SO416olhCPVV2T5zZiz0fwnc6REFwxak3t5eAUU5foAoGCCqGSM49
                AwEHoUQDQgAEYaD/wIma6X+AAyDt3mnKA4I6YtCMd+xlf5JEfUIXD+b6gHEed6XR
                A8ZvE2zITshs2fMHiF1ekDvR47+8pMUfBw==
                -----END EC PRIVATE KEY-----
                """
        ),
        KeyFixture(
            name: "sec1_p384", kind: .ecdsaP384, isEncrypted: false, comment: "",
            publicKey: """
                ecdsa-sha2-nistp384 \
                AAAAE2VjZHNhLXNoYTItbmlzdHAzODQAAAAIbmlzdHAzODQAAABhBGwJ9kSTTTYX9Sci7UuYccRvxNF3YuOMA5YCB6mth3oVYgitnNthIoSOH1fo5u8DJwULecokIDlTAfMwBfvL6r6dpvZIqL69Lj5pGpJb7eRfva5f8Et02tO7jaV8NiQ0Lw==
                """,
            fingerprint: "SHA256:kFoWej+YpVSLg+bt7eOcmocPO9HP6lNFmY3D3uhMsXY",
            text: """
                -----BEGIN EC PRIVATE KEY-----
                MIGkAgEBBDAaI4aAbIYGow2630PfAP7YSHhfNDI8SWiW8+960bdl80TIjKG5NlVS
                UUA7oRwBYYegBwYFK4EEACKhZANiAARsCfZEk002F/UnIu1LmHHEb8TRd2LjjAOW
                AgeprYd6FWIIrZzbYSKEjh9X6ObvAycFC3nKJCA5UwHzMAX7y+q+nab2SKi+vS4+
                aRqSW+3kX72uX/BLdNrTu42lfDYkNC8=
                -----END EC PRIVATE KEY-----
                """
        ),
        KeyFixture(
            name: "sec1_p521", kind: .ecdsaP521, isEncrypted: false, comment: "",
            publicKey: """
                ecdsa-sha2-nistp521 \
                AAAAE2VjZHNhLXNoYTItbmlzdHA1MjEAAAAIbmlzdHA1MjEAAACFBAE8YJEY6aBbS5YsmuWFsrTpBvDe9SDW63WTlQ+XKhoczRjZ2sFZQix8kLDCTjaWPEIyxABwYZWLCy4M/hsGr/c0RQCq2aimCp8m3VFYZvDbl0CkgY+je9OjoqzGIYs8sjlo1ngvQMz7s0hvCX8CoBPZj0ZuLyyWyREtZJAVwpGWYpIA9g==
                """,
            fingerprint: "SHA256:L76DYIs/t5fM/y6ZbvkhU1qhX6P/kIZiM+1BFvJIFiE",
            text: """
                -----BEGIN EC PRIVATE KEY-----
                MIHcAgEBBEIBXeBVtCwtI8AGeAW/AtDBplAB3yBK+RbgFtBcb0Qe7GuzX3bbW+vj
                nX0aqyb0mCo8AIgNbFZM0lxtjJ390vcFgUWgBwYFK4EEACOhgYkDgYYABAE8YJEY
                6aBbS5YsmuWFsrTpBvDe9SDW63WTlQ+XKhoczRjZ2sFZQix8kLDCTjaWPEIyxABw
                YZWLCy4M/hsGr/c0RQCq2aimCp8m3VFYZvDbl0CkgY+je9OjoqzGIYs8sjlo1ngv
                QMz7s0hvCX8CoBPZj0ZuLyyWyREtZJAVwpGWYpIA9g==
                -----END EC PRIVATE KEY-----
                """
        ),
    ]
}

extension RefusedFixture {
    static let all: [RefusedFixture] = [
        RefusedFixture(
            name: "ed25519_cbc", error: .unsupportedCipher("aes256-cbc"),
            text: """
                -----BEGIN OPENSSH PRIVATE KEY-----
                b3BlbnNzaC1rZXktdjEAAAAACmFlczI1Ni1jYmMAAAAGYmNyeXB0AAAAGAAAABAF8q9LgX
                LmHlDgF08u8xZrAAAAAgAAAAEAAAAzAAAAC3NzaC1lZDI1NTE5AAAAIEP6RiuI6yXcggFl
                W1Ku29wIRmf/gxeMokKbMUYkc3CIAAAAkM4sdUpH0gxvM4jqLY5KynKpj6BqfS3y+NCt5q
                nOK1Su8cJFW5cm8z2H1oj7NqjutZkSOKzf5KDh4p1BgB8BzixlTVzd3YF4AKM8/TS6nWIV
                ywwDiHtW7oAEHs+j4bTaQ0MG7F/1QBhgV6L+lUilo8fNxdken4cZHbDqghbjfsWTevXlV+
                JrYgzFUQ/99UVwBQ==
                -----END OPENSSH PRIVATE KEY-----
                """
        ),
        RefusedFixture(
            name: "rsa_plain", error: .unsupportedAlgorithm("RSA"),
            text: """
                -----BEGIN OPENSSH PRIVATE KEY-----
                b3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQAAAAAAAAABAAABFwAAAAdzc2gtcn
                NhAAAAAwEAAQAAAQEApkFUcxjJDCE8Indx+7gJ+ZoyxF0JzWqOj/5CcMnB4UHD40b3wFo0
                4RqRSkMhZsPKQ/VAbQj3gqvyGMlYinLjRZcbe/rY1ch9yoQzbb1fT2JRT6k9RjERwIgeVC
                C4KAhOymTzmokS1Y8njyjZQuRv8PSYroC7mEEWEhDXUbnCSa3YYPohs8BWJufNfd3pBItf
                x/XqmliJKujamFr28TT1arImd9tqu6hl6D5aD/fGK1PD2QEG9HN2BZmaB+I8qK76WLUB+V
                ChCXUNszxevW4EpfhkttW5ojkr28uPj2uGAYmIU1RL2Z3zyZMEcFkrY0lyQEZBd7EqAYFO
                uItxsonrSQAAA8jCd0HwwndB8AAAAAdzc2gtcnNhAAABAQCmQVRzGMkMITwid3H7uAn5mj
                LEXQnNao6P/kJwycHhQcPjRvfAWjThGpFKQyFmw8pD9UBtCPeCq/IYyViKcuNFlxt7+tjV
                yH3KhDNtvV9PYlFPqT1GMRHAiB5UILgoCE7KZPOaiRLVjyePKNlC5G/w9JiugLuYQRYSEN
                dRucJJrdhg+iGzwFYm58193ekEi1/H9eqaWIkq6NqYWvbxNPVqsiZ322q7qGXoPloP98Yr
                U8PZAQb0c3YFmZoH4jyorvpYtQH5UKEJdQ2zPF69bgSl+GS21bmiOSvby4+Pa4YBiYhTVE
                vZnfPJkwRwWStjSXJARkF3sSoBgU64i3GyietJAAAAAwEAAQAAAQAA/cAHafM5NvGqVslu
                TOGO9YXkgDMx9CNCm6tZ0LhHd318ryKYUEKZS5c3UXnVslxKPYK9PsHJek9Yn6OcsT1aLp
                fzs5+qBbVVDglCxEXFUFqh09asah0EoqYyt9Ik8qYxm7gWtOSVqUrLvZeRZZFXmE+TpiZz
                QEfIIvIbO5eiwVlOpQFb0GMrBpr0FDnCFSCiOIngeGSzC6/Y23oZrp6NRzSng5a1cKHA0S
                bbxKyZIzqFi/68bqCofeGyB3aVX/jY6n9gzLPzLeR81CpVng5/vIlYUMNB0kcXwyXZx5Qx
                Tq0GOgC8UnUku0INjWfqcGVJFnBeX+XSyONVsdYWUBavAAAAgQDYGbYWnl/CuhwRLAI2Ua
                ZFmKRnDzKp3H/ELIDa3cwM4NK1RnN9P65m+JQKs/MZlaqEHqLn9kqmUB0xSNN10aB9FPau
                H9TwrU1ZZtnB5Ym7ZFiMtLFlj3EDCFd9ycEispOIj9imIOIwnjbuY6nFiQc1Qigca4qUv/
                wuT3mChA6KxQAAAIEA4BopifDSPa4ow9mNNrHZ8GNcTcWXhhSuVQusFbCxZ0gfofuLnH8B
                yK35NkEPzdKzGDQPg7br4U41TS85/ifbuBpaEOz51/TVIB6kWxw4QGZTjzsxmk63gR44qK
                I2tHi1kKXhMgKPYH4VnQ7ryahDoC3AL+6tvdbmGPok0NsR1icAAACBAL3rVozklhx8HsiV
                Gn+sDJ2oUuPC6YWvPOKU6Z9AZSmoKWE2unRVBbDQ2RIrsaCGGZLEu+ebSO02v5NWP13H5r
                5SpDrqELGfH2cl8bFE+erjhF/MXA4cPyv2MLOrFDqQcuJL/GliDkunwj0LP1AkZ2V/17FL
                jda3NL8tV6BdsQkPAAAADXRlc3Qtb25seSByc2EBAgMEBQ==
                -----END OPENSSH PRIVATE KEY-----
                """
        ),
        RefusedFixture(
            name: "rsa_ctr", error: .unsupportedAlgorithm("RSA"),
            text: """
                -----BEGIN OPENSSH PRIVATE KEY-----
                b3BlbnNzaC1rZXktdjEAAAAACmFlczI1Ni1jdHIAAAAGYmNyeXB0AAAAGAAAABDNM5lWm/
                5NSQUB51aOAYEZAAAAAgAAAAEAAAEXAAAAB3NzaC1yc2EAAAADAQABAAABAQC77V5hZeEh
                rDDIYFOTMb5upu4YOdXLnRZONdzOCpUxTTGcdNMdf188qV8rks0d431dKq8DAuvjXuiA64
                h/+9imn4ioSRxCHYthbgvCc351eJMHHPkyracFkTQeW8w9oDIGpkEZvk7sTnTgQ8KhDHoc
                QfPiS8ZpIHeeDjvAFgQPSZrqRt0E0rIn1nvFnBj1d3L1KCjG2XydkQeERsGxRfGouynKhh
                OrN75UFd11H/lMHBo5zQTO4at/7aQ/gTR1XyshJV34o5LRV6NFsYzpjwBChyYMXEbVJ7ht
                ZR69KkqQBQEKqmh5ZREodlNCQM8o9mBBuHRZHZJdRWkqeoC4nUFZAAAD0NO+qNSdwkPXQH
                BGdBNsxhiirKG//aVTXVK2Tn9pwxpTwZgaiwho0cyQBSPR6ElAxwqgSsyPRNSZ1LjAmnb2
                lzJBEge8g1Psr16QixUXTA9vNpVge6Shn7C74mVNWNwQhrlAcaAwyaXwuEd/oBr9sxhXXx
                UhaLD0uqf7KBIsT0ZUV5AAmKGfyxKg28KH83c78bmFVPEAcHF5DVHHEAeUJIqiJUUVGCcY
                x4939qFsDC52DZBISrqN4+ivOj+RxO7kVbj9rULwl4dDsy8GR8rLNoj/bcPNZB1aEEB5lX
                3wGVfc0ji1SvdHyoDnwjXTVv6S+GAoSlugWrF+aezqGKYG5j/UyrYd+ZriJlbfAHZixCqr
                oabI5jHT5Q5DKlbT+EHzY4GJdx8YAjLYPrCfDYfP8DnXPhFqXaoLUfQRheFpAGrlVJZ01U
                xZRDUTi59dIzccTUeITVoo6xUzjE/kj/UyPL5Nrt9bT87GXJ6OR/jVGOCmUBuJDfvKYMzv
                ofuClHGyIJkuISdY/Mi+F7FGXCyQ8bUxthlKd0yCA1Imbm1v7FZ4Doqn3fR6IezNeYSeiT
                YxtvHQdrFJKsIvBemzmYy4aKvcL1PVM3qCloqhhp6PMJKLrVS/XiEpmtMEP4Ml0QH6tfvf
                Wc2vLxHAmY1aDP7kK1ofo0TNQgmnD2CyyYX+gSbrUokFiUWw6wFRRgP9fndvf7gZTHroqc
                OKRGA747iH8llL5tSh5bfLZushQ9lkzXvkEuOhE/wH8VMG36flGXm2hYpE9nI0nWyKFRaL
                u/urUqlMVSFpZz4fW5DunbpB/9bnth4EXAu5sP+19sJVM6/PiNRFdRHEJRNU3J/9FgqJAH
                NykV4c1d0mf5xrGKFupDclvafjnckpBOImq0FSb3TDO7zr4x1Sd7FlbAnwIok5HUQFgp4h
                t43s6aJqmg8G6sunZypnAi4lYNAeDccBP1kqegSArLWD/kQKkOrZq8JImPsJY+7AfzUI6B
                5U2gxIp7woybfiFyorupBB5aCAzsOooOKlMlntdO6AmTzaung0iL7zx8zoK/2i4hIeoQw8
                b97enz3e26C61ya18jaFvRZtlgajCzvXYdgSepYV3kfZBL2oBZiN6AfUvGSB9mRZOPwnEU
                DrY7fCiHEuhG5Eoju3OQ94RsWtedWS+76pT3dhuY68OVxPbpH2F7fjtmN1cQCUpG1y/g9u
                wMmgYjpfL0B7yIkP33mJpxDL/AIENnnxh6E4uGYY7/P1n1F/R8YGwJF+hn1YXAtRY3ysHv
                U08hFBr5gmmKA9OUYl0TKiOT/ea7Y=
                -----END OPENSSH PRIVATE KEY-----
                """
        ),
        RefusedFixture(
            name: "pkcs1_rsa", error: .unsupportedAlgorithm("RSA"),
            text: """
                -----BEGIN RSA PRIVATE KEY-----
                MIIEowIBAAKCAQEA/dziC2IzlbURNiIx8s8bqNhg9/gBRpcdjQ2CP/nKPxIK8SMg
                3/0h9nOx5JQk2amN1lJcpcs8Ioi+v1qEF+vwlUA0UlrmMKVsjh4175QLt/qIwiQt
                KQWJYgLBDKQ649pA8ngqIgmtqoFyQi52KlhoS2HRTH/yEKh2fVZcMsHS28JV5CKk
                kAm75d04E962apMGxuDVkSThXXp4YCAADxIUg9s+fFVjeR5+uomGaqGw1VgBfJ/f
                V2E+9Q+Z/fykAmA+RHT4YtSDgPIzQFwQ3fmOa050WsZ6vuAy48RYK7PmHIlHDtRT
                /WCqUg3oI8UQbO+Tb3kmCqYPg+MQfH7VEPlvgQIDAQABAoIBACQn73HbnKk3zqm9
                GQwR/0h++OCYS+Y345eRUvm1o95zvWc2r5n3PX0SYUXC67Ssd20M8fETDw+EFla+
                l42opu065bjNBXfsN5fOKbRji3+6iPvNlzj+duCkr8YTJegJz7I49xc99aQRJ6rR
                XzcMvF3wIpUYq+s/cxDK2frIrDVsIZ2RVxbJ4m4xtYE/HiDXivBjkk/LkayBWiQV
                t4rwFiPHcuhjWPQrzuWJI0q1J9mGsSwWbpz/rWuKnx/dLR5R2hMMG9vMifzeqCTr
                4rdsK+I4fHTZhJq5YYM2zq+7co1Fi7Qq5mexJvObbLdwwBHvBZR4j53cjD1fB77P
                e6P18dkCgYEA/5N0vJES9nEKIvG906LdISWGfDlpNMT8dffs1ikAjZauDDOQ6maN
                OO6ikeayfVmxc+Rtahq7rqNNgxgk+AuOoJMJu9HSPFcCSqEBuJ2RMh7AEPAEBroD
                yOhPTasl2pEwT1zkZgolbwXBHBxmNbLiRYowEV0rIDrWmIPT1aS4Ua8CgYEA/kiz
                C19skAbzIAXcqmRhX8pQdMlkatMaKKe5Sj6AhTrOHfAsKeCvW5daEcGhybURKyqc
                eFME1RJmy6A5uOxevhYt4sY0o5uTSeOI3sVK7GNBWxj5YFHuIAYXBnurVDSDH3i1
                cLQ3l/qrBqSmO1wA67jnxMy99msh8MM1DQqujc8CgYAT4nojrbnm+LaML3jQfYxs
                5smG4sSfuW/XEdoYc4o6ee3Cv0RYKHB2bIKzjVp3zEG1PaGRrtDJbqU6POercOLA
                9Y+9UD7mOPLRsaM7pO7GEoRpDPOTPmfK+uAor9c7IS68DgMrOUDeWXlD4aXGKcvX
                E0BYKYKQeGN37FHP/ofkuwKBgFmO7VByGWBYskRzDBcPJ6R/MvsO+0kMdMgg2oel
                n8pMvc+ZiVRuiBRwKA7c7ciG9zcG2Pkf9DG/O2k4U1woE+5LDXozaNK+to9tjgU3
                432CL8CP+TTNZlrtCisEX4FWxV/OOckqD/J9HMNINivt6X0cMLUFj1o8vUV42zRu
                sK/NAoGBANa1rfB8MZAPNQ0k/chwoBdzp6vCVvvhbmMj1cA2w1KQ9HKMSe08vJnt
                KHG/Vbp3IzA8EBlZsfO0LvacW4dbuIZcF4MR9zUzv06SbAF4yhUQZJo2i1eeiQ8C
                3QkcvOh/ifNF+3d0an5NYKCvePE6SllmwlOVed4BvJ3tl6auhXUU
                -----END RSA PRIVATE KEY-----
                """
        ),
        RefusedFixture(
            name: "pkcs8_rsa", error: .unsupportedAlgorithm("RSA"),
            text: """
                -----BEGIN PRIVATE KEY-----
                MIIEvQIBADANBgkqhkiG9w0BAQEFAASCBKcwggSjAgEAAoIBAQD93OILYjOVtRE2
                IjHyzxuo2GD3+AFGlx2NDYI/+co/EgrxIyDf/SH2c7HklCTZqY3WUlylyzwiiL6/
                WoQX6/CVQDRSWuYwpWyOHjXvlAu3+ojCJC0pBYliAsEMpDrj2kDyeCoiCa2qgXJC
                LnYqWGhLYdFMf/IQqHZ9VlwywdLbwlXkIqSQCbvl3TgT3rZqkwbG4NWRJOFdenhg
                IAAPEhSD2z58VWN5Hn66iYZqobDVWAF8n99XYT71D5n9/KQCYD5EdPhi1IOA8jNA
                XBDd+Y5rTnRaxnq+4DLjxFgrs+YciUcO1FP9YKpSDegjxRBs75NveSYKpg+D4xB8
                ftUQ+W+BAgMBAAECggEAJCfvcducqTfOqb0ZDBH/SH744JhL5jfjl5FS+bWj3nO9
                Zzavmfc9fRJhRcLrtKx3bQzx8RMPD4QWVr6Xjaim7TrluM0Fd+w3l84ptGOLf7qI
                +82XOP524KSvxhMl6AnPsjj3Fz31pBEnqtFfNwy8XfAilRir6z9zEMrZ+sisNWwh
                nZFXFsnibjG1gT8eINeK8GOST8uRrIFaJBW3ivAWI8dy6GNY9CvO5YkjSrUn2Yax
                LBZunP+ta4qfH90tHlHaEwwb28yJ/N6oJOvit2wr4jh8dNmEmrlhgzbOr7tyjUWL
                tCrmZ7Em85tst3DAEe8FlHiPndyMPV8Hvs97o/Xx2QKBgQD/k3S8kRL2cQoi8b3T
                ot0hJYZ8OWk0xPx19+zWKQCNlq4MM5DqZo047qKR5rJ9WbFz5G1qGruuo02DGCT4
                C46gkwm70dI8VwJKoQG4nZEyHsAQ8AQGugPI6E9NqyXakTBPXORmCiVvBcEcHGY1
                suJFijARXSsgOtaYg9PVpLhRrwKBgQD+SLMLX2yQBvMgBdyqZGFfylB0yWRq0xoo
                p7lKPoCFOs4d8Cwp4K9bl1oRwaHJtRErKpx4UwTVEmbLoDm47F6+Fi3ixjSjm5NJ
                44jexUrsY0FbGPlgUe4gBhcGe6tUNIMfeLVwtDeX+qsGpKY7XADruOfEzL32ayHw
                wzUNCq6NzwKBgBPieiOtueb4towveNB9jGzmyYbixJ+5b9cR2hhzijp57cK/RFgo
                cHZsgrONWnfMQbU9oZGu0MlupTo856tw4sD1j71QPuY48tGxozuk7sYShGkM85M+
                Z8r64Civ1zshLrwOAys5QN5ZeUPhpcYpy9cTQFgpgpB4Y3fsUc/+h+S7AoGAWY7t
                UHIZYFiyRHMMFw8npH8y+w77SQx0yCDah6Wfyky9z5mJVG6IFHAoDtztyIb3NwbY
                +R/0Mb87aThTXCgT7ksNejNo0r62j22OBTfjfYIvwI/5NM1mWu0KKwRfgVbFX845
                ySoP8n0cw0g2K+3pfRwwtQWPWjy9RXjbNG6wr80CgYEA1rWt8HwxkA81DST9yHCg
                F3Onq8JW++FuYyPVwDbDUpD0coxJ7Ty8me0ocb9VuncjMDwQGVmx87Qu9pxbh1u4
                hlwXgxH3NTO/TpJsAXjKFRBkmjaLV56JDwLdCRy86H+J80X7d3Rqfk1goK948TpK
                WWbCU5V53gG8ne2Xpq6FdRQ=
                -----END PRIVATE KEY-----
                """
        ),
        RefusedFixture(
            name: "pkcs8_k1", error: .unsupportedAlgorithm("ECDSA secp256k1"),
            text: """
                -----BEGIN PRIVATE KEY-----
                MIGEAgEAMBAGByqGSM49AgEGBSuBBAAKBG0wawIBAQQgjILEPxE7dL87/dfqQpOu
                9mfz33nf7dOuuNS43hGhUjahRANCAAR8kKygM6PhRqg0ToLNCNO8yLt+UTg8SzGC
                r93dbrHMjW0smJde7TWHt6Lfg1bRXMPWYzyd7PGHV/Ha+2kH9bmV
                -----END PRIVATE KEY-----
                """
        ),
        RefusedFixture(
            name: "pkcs8_x25519", error: .unsupportedAlgorithm("X25519"),
            text: """
                -----BEGIN PRIVATE KEY-----
                MC4CAQAwBQYDK2VuBCIEIJhWp1QZRQecPjaLIGR/TR6zVfKglIt0id+xjqNMg+lQ
                -----END PRIVATE KEY-----
                """
        ),
        RefusedFixture(
            name: "sec1_encrypted", error: .unsupportedCipher("PEM"),
            text: """
                -----BEGIN EC PRIVATE KEY-----
                Proc-Type: 4,ENCRYPTED
                DEK-Info: AES-128-CBC,DE89343B7E8295CEA80281437055D715

                6BYSkhph9v+ftveOcCteeqnw/L4G3awqN5RE9FJyJy+tHqArBwJHcaFgPGq2V+iT
                fsyHlTwJdz7VAmxScEBvs0oulizD3oPujn2LbrtKhjL4BOAVxWXNBk3ZeWUpmzSO
                AYKlnr2Lq3wtbJm8yTpvxdrgcYwivXhGeTsvPLfCKHJkm/FZkYt0sXeaESHP7mtz
                QFIFwAjoPPRF1+lDqUMBu5hlAnyy+6URbJaUxa2IH4U=
                -----END EC PRIVATE KEY-----
                """
        ),
        RefusedFixture(
            name: "pkcs8_encrypted", error: .unsupportedCipher("PKCS#8"),
            text: """
                -----BEGIN ENCRYPTED PRIVATE KEY-----
                MIIBHDBXBgkqhkiG9w0BBQ0wSjApBgkqhkiG9w0BBQwwHAQILjHsCZU6yWICAggA
                MAwGCCqGSIb3DQIJBQAwHQYJYIZIAWUDBAEqBBAsOE2EbhVqAWqNBQnWvmO/BIHA
                eevLAFdDn+Blkw/oaPqqMKftL2Crc3XZIEkuY2b8kIRCue66+tYPhQTDIcgv7Dt6
                I37fB1qhakWhPZ176Mp6jXwOsAhU6tNu1VN+v0NZnml1993nceZDC0/7kCqTrl0B
                LKz6rld7L35JtI/lbwMC5xoo6K7PsISadGyzue3oyEpUP4ewJ4vWXxxf9nj0M08+
                KLEktPYxvZa85+A2p+DqBHq82zMwEAiNmhAEruh2SIYA7J+DGIjNV51RcWBOg1BO
                -----END ENCRYPTED PRIVATE KEY-----
                """
        ),
    ]
}
