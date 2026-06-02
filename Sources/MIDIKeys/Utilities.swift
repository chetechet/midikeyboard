extension Int {
    var isBlackPianoKey: Bool {
        [1, 3, 6, 8, 10].contains(self % 12)
    }

    var signedDisplay: String {
        self > 0 ? "+\(self)" : "\(self)"
    }
}
