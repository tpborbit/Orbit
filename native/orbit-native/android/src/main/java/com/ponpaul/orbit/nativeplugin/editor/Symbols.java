package com.ponpaul.orbit.nativeplugin.editor;

import android.content.SharedPreferences;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/** symbols for typing (EditorSymbols.swift): raised and lowered characters, Greek, arrows, signs and the ones
 *  pharmacy notes need. They're ordinary Unicode, so they sync, search and export like any other text. */
final class Symbols {
    private Symbols() {}
    private static final String PLAIN_UP = "0123456789+-−=()abcdefghijklmnoprstuvwxyz";
    private static final String RAISED = "⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻⁻⁼⁽⁾ᵃᵇᶜᵈᵉᶠᵍʰⁱʲᵏˡᵐⁿᵒᵖʳˢᵗᵘᵛʷˣʸᶻ";
    private static final String PLAIN_DOWN = "0123456789+-−=()aehijklmnoprstuvx";
    private static final String LOWERED = "₀₁₂₃₄₅₆₇₈₉₊₋₋₌₍₎ₐₑₕᵢⱼₖₗₘₙₒₚᵣₛₜᵤᵥₓ";
    static final String[] LIST = {
        "→", "←", "↑", "↓", "↔", "⇌", "±", "≤", "≥", "≠", "≈", "×", "÷", "°", "℃", "µ", "½", "∞", "√",
        "α", "β", "γ", "δ", "ε", "θ", "κ", "λ", "π", "ρ", "σ", "τ", "φ", "ψ", "ω", "Δ", "Σ", "Ω",
        "℞", "µg", "t½", "Na⁺", "K⁺", "Ca²⁺", "Mg²⁺", "Cl⁻", "HCO₃⁻", "O₂", "CO₂", "H₂O", "IC₅₀", "EC₅₀", "LD₅₀", "‰", "•",
    };

    /** the last ones used first */
    static List<String> ordered(SharedPreferences p) {
        List<String> l = new ArrayList<>();
        for (String x : p.getString("symbols-recent", "").split("\n")) if (Arrays.asList(LIST).contains(x)) l.add(x);
        for (String x : LIST) if (!l.contains(x)) l.add(x);
        return l;
    }
    static void used(SharedPreferences p, String s) {
        StringBuilder b = new StringBuilder(s);
        int n = 1;
        for (String x : p.getString("symbols-recent", "").split("\n")) if (!x.equals(s) && !x.isEmpty() && n++ < 8) b.append('\n').append(x);
        p.edit().putString("symbols-recent", b.toString()).apply();
    }

    private static char plain(char c) {
        int i = RAISED.indexOf(c);
        if (i >= 0) return PLAIN_UP.charAt(i) == '−' ? '-' : PLAIN_UP.charAt(i);
        i = LOWERED.indexOf(c);
        if (i >= 0) return PLAIN_DOWN.charAt(i) == '−' ? '-' : PLAIN_DOWN.charAt(i);
        return c;
    }
    static char small(char c, boolean up) {
        int i = (up ? PLAIN_UP : PLAIN_DOWN).indexOf(c);
        return i < 0 ? c : (up ? RAISED : LOWERED).charAt(i);
    }
    /** raised (or lowered) as far as Unicode has it; all of it that way already: back to ordinary */
    static String shifted(String s, boolean up) {
        String forms = up ? RAISED : LOWERED;
        StringBuilder base = new StringBuilder();
        for (char c : s.toCharArray()) base.append(plain(c));
        int could = 0, already = 0;
        for (char c : base.toString().toCharArray()) if (small(c, up) != c) could++;
        for (char c : s.toCharArray()) if (forms.indexOf(c) >= 0) already++;
        if (could > 0 && already == could) return base.toString();
        StringBuilder out = new StringBuilder();
        for (char c : base.toString().toCharArray()) out.append(small(c, up));
        return out.toString();
    }
}
