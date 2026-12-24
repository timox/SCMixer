from pathlib import Path
src = Path(__file__).parent
needle = 'unit.unit->compute(count, inputs, outputs);'
code = (src/'Graph.h').read_text(encoding='utf8')
assert code.count(needle) == 1
Path('TimedGraph.h').write_text(code.replace(needle, '''auto t0 = Clock::now();
        unit.unit->compute(count, inputs, outputs);
        stage[index] += std::chrono::duration<double>(Clock::now()-t0).count();
        calls[index]++;'''),encoding='utf8')
