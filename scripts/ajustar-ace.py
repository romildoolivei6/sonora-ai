"""Dois ajustes no acestep.cpp: número de núcleos escolhido pelo aplicativo e andamento da montagem do áudio."""
import pathlib, sys
src = pathlib.Path(sys.argv[1])
def patch(name, old, new):
    p = src / name; s = p.read_text(encoding="utf-8"); assert s.count(old) == 1, (name, old); p.write_text(s.replace(old, new), encoding="utf-8")
# Número de núcleos escolhido pelo aplicativo
patch("backend.h", "int n = (int) std::thread::hardware_concurrency() / 2;", 'const char * e = getenv("ACE_THREADS");\n    if (e && atoi(e) > 0) {\n        return atoi(e);\n    }\n    int n = (int) std::thread::hardware_concurrency() / 2;')
# Andamento da montagem do áudio, bloco a bloco
patch("vae.h", "        // Determine upsample factor from first tile\n", '        fprintf(stderr, "[VAE] Tile %d/%d\\n", i + 1, num_steps);\n\n        // Determine upsample factor from first tile\n')
