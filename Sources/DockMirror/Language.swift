import Foundation

/// Oberflächentexte: deutsch, wenn der Mac deutsch eingestellt ist, sonst englisch.
let isGerman = (Locale.preferredLanguages.first ?? "de").hasPrefix("de")
func L(_ de: String, _ en: String) -> String { isGerman ? de : en }
