import SwiftUI

extension Binding {
    /// True while the optional has a value. A write of `false` removes the value. For alerts, dialogs and sheets.
    func isPresent<Wrapped>() -> Binding<Bool> where Value == Wrapped? {
        Binding<Bool> {
            wrappedValue != nil
        } set: { isPresent in
            if !isPresent { wrappedValue = nil }
        }
    }
}
