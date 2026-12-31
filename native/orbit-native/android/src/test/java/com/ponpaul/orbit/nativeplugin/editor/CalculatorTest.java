package com.ponpaul.orbit.nativeplugin.editor;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;

/** the calculator: the iPad's sums, modes and keys */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34, qualifiers = "w1280dp-h800dp-land-mdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
public class CalculatorTest {
    private static final CalcMath.Env E = new CalcMath.Env();
    private static String sum(String t) { return CalcMath.show(E.run(t), E.setup, true); }
    private static String error(String t) { try { E.run(t); return ""; } catch (CalcMath.Err e) { return e.getMessage(); } }

    @Test public void maths() {
        assertEquals("14", sum("2×(3+4"));
        assertEquals("1/2", sum("sin(30)"));
        assertEquals("2π", sum("2π"));
        assertEquals("−9", sum("−3²"));
        assertEquals("120", sum("5!"));
        assertEquals("3/10", sum("0.1+0.2"));
        assertEquals("√2/2", sum("√(0.5)"));
        assertEquals("5/6", sum("1⌟2+1⌟3"));
        assertEquals("−2", sum("(−8)^(1⌟3)"));
        assertEquals("10", sum("5ᴄ2"));
        assertEquals("20", sum("5ᴘ2"));
        assertEquals("9", sum("∫(X²,0,3)"));
        assertEquals("6", sum("d/dx(X²,3)"));
        assertEquals("55", sum("Σ(X,1,10)"));
        assertEquals("6", sum("GCD(12,18)"));
        assertEquals("3", sum("log(2,8)"));
        assertEquals("30", sum("sin⁻¹(0.5)"));
        assertEquals("100", sum("212" + CalcMath.WJ + "°F▸°C" + CalcMath.WJ));
        assertEquals("Math ERROR", error("1÷0"));
        assertEquals("Syntax ERROR", error("2+×"));
        assertEquals("1.5×10¹²", CalcMath.decimal(1.5e12, E.setup));
        assertEquals("2.5 k", CalcMath.eng(2500, 0, true));
        assertEquals("1°30′0″", CalcMath.dms(1.5));
        assertEquals("2²×3×5", CalcMath.factor(60));
        E.complexMode = true;
        assertEquals("−1", sum("i²"));
        assertEquals("1 + 2i", sum("(1+i)+i"));
        E.complexMode = false;
        E.mats.put("MatA", new double[][] {{1, 2}, {3, 4}});
        assertEquals("−2", sum("det(MatA)"));
        assertEquals("[−2, 1]\n[3/2, −1/2]", sum("MatA⁻¹"));
        assertEquals("FF", CalcMath.baseShow(CalcMath.baseRun("250+5", 0, 0), 1));
        assertEquals("1000", CalcMath.baseShow(CalcMath.baseRun("1100 and 1010", 2, 0), 2).replaceFirst("^0+", ""));
        assertEquals(2.0, CalcMath.solve(x -> x * x - 4, 1), 1e-9);
        assertEquals(2, CalcMath.polyRoots(new double[] {1, -5, 6}).size());
        assertEquals("2 < x < 3", CalcMath.inequality(new double[] {1, -5, 6}, "<", v -> CalcMath.decimal(v, E.setup)));
        assertEquals(0.975, CalcMath.phi(1.959963984540054), 1e-12);
        assertEquals(1.959963984540054, CalcMath.inverseNormal(0.975, 1, 0), 1e-9);
        assertEquals(0.24609375, CalcMath.binomialPD(5, 10, 0.5), 1e-12);
    }

    @Test public void pharmacy() {
        assertEquals(85, CalcMath.pharmacy(3, new Double[] {38.0, 60.0, 1.0, null}, false).get(0).value, 1e-9);
        assertEquals(72.25, CalcMath.pharmacy(3, new Double[] {38.0, 60.0, 1.0, null}, true).get(0).value, 1e-9);
        assertEquals(400, CalcMath.pharmacy(2, new Double[] {50.0, 100.0, 10.0, null}, false).get(1).value, 1e-9);
        assertEquals(125, CalcMath.pharmacy(1, new Double[] {1000.0, 8.0, 20.0, null}, false).get(0).value, 1e-9);
    }

    private static void keys(Rig r, String... k) { for (String x : k) r.tap(x); }
    private static String answer(Rig r) { return ((android.widget.TextView) byLabel(r.s, "Answer")).getText().toString(); }
    private static android.view.View byLabel(android.view.View v, String l) {
        if (l.contentEquals(v.getContentDescription() == null ? "" : v.getContentDescription())) return v;
        if (v instanceof android.view.ViewGroup) for (int i = 0; i < ((android.view.ViewGroup) v).getChildCount(); i++) { android.view.View f = byLabel(((android.view.ViewGroup) v).getChildAt(i), l); if (f != null) return f; }
        return null;
    }

    @Test public void keysAndModes() throws Exception {
        Rig r = new Rig("calc", false, Rig.config(false));
        r.s.prefs.edit().clear().commit();
        keys(r, "Insert", "Calculator", "2", "×", "(", "3", "+", "4", ")", "=");
        assertEquals("14", answer(r));
        r.shot("sums");
        keys(r, "+", "1", "=");
        assertEquals("15", answer(r));
        keys(r, "AC", "SHIFT");
        r.shot("shift");
        keys(r, "SHIFT", "ALPHA");
        r.shot("alpha");
        keys(r, "ALPHA", "Put on page");
        r.shot("putmenu");
        r.s.ui.closeAll();
        keys(r, "AC", "7", "×", "6", "=", "Put on page", "Put working on page");
        assertTrue(r.last("text").data().optString("text").startsWith("7×6 = 42"));
        keys(r, "MENU");
        r.shot("menu");
        keys(r, "Statistics", "1", "=", "2", "=", "3", "=");
        r.shot("statistics");
        keys(r, "MENU", "Distribution");
        r.shot("distribution");
        keys(r, "MENU", "Spreadsheet", "5", "=", "7", "=");
        r.shot("spreadsheet");
        keys(r, "MENU", "Table", "ALPHA", "X", "x²", "=");
        r.shot("table");
        keys(r, "MENU", "Equation/Func", "1", "=", "1", "=", "3", "=", "1", "=", "−", "1", "=", "1", "=");
        r.shot("equation");
        keys(r, "MENU", "Inequality");
        r.shot("inequality");
        keys(r, "MENU", "Ratio", "2", "=", "4", "=", "1", "0", "=");
        r.shot("ratio");
        keys(r, "MENU", "Pharmacy", "6", "0", "=", "5", "=");
        r.shot("pharmacy");
        keys(r, "MENU", "Matrix", "OPTN");
        r.shot("optn");
        keys(r, "MatA", "1", "=", "2", "=");
        r.shot("matrix");
        keys(r, "MENU", "Base-N", "HEX", "F", "F", "=");
        assertEquals("FF", answer(r));
        r.shot("basen");
        keys(r, "DEC", "SHIFT", "SETUP");
        r.shot("setup");
        r.s.ui.closeAll();
        keys(r, "MENU", "Calculate", "Minimise calculator");
        r.shot("pill");
        keys(r, "Show calculator", "Close calculator");
        assertEquals(null, byLabel(r.s, "Close calculator"));
    }

    @Test @Config(qualifiers = "w390dp-h844dp-port-mdpi") public void phone() throws Exception {
        Rig r = new Rig("calcph", true, Rig.config(true));
        r.s.prefs.edit().clear().commit();
        r.tap("More"); r.tap("Calculator");
        keys(r, "1", "÷", "3", "=");
        assertEquals("1/3", answer(r));
        r.shot("sums");
        r.s.back();
        assertEquals(null, byLabel(r.s, "Close calculator"));
    }
}
