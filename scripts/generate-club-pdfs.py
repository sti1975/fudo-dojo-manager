from pathlib import Path
import gzip
import re

from pypdf import PdfReader
from weasyprint import HTML

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "club-documents"
OUT.mkdir(exist_ok=True)

PRINT_CSS = """
@page { size: A4; margin: 13mm 16mm 14mm; }
@media print {
  html, body { background: #fff !important; color: #202a24 !important; }
  body { font-family: sans-serif !important; font-size: 9.5pt !important; line-height: 1.28 !important; }
  main { max-width: none !important; margin: 0 !important; padding: 0 !important; }
  header, section { background: #fff !important; border: 0 !important; border-radius: 0 !important; box-shadow: none !important; padding: 0 !important; margin: 0 0 4mm !important; }
  .actions, button, a.btn { display: none !important; }
  h1 { font-size: 15pt !important; line-height: 1.2 !important; margin: 0 0 4mm !important; }
  h2 { font-size: 11.5pt !important; line-height: 1.2 !important; margin: 4mm 0 2mm !important; break-after: avoid !important; }
  h3 { font-size: 9.8pt !important; line-height: 1.2 !important; margin: 2.5mm 0 1mm !important; break-after: avoid !important; }
  p { font-size: 9pt !important; line-height: 1.25 !important; margin: 1mm 0 !important; }
  .foot { font-size: 8pt !important; margin-top: 5mm !important; }
}
"""

def read_html(name):
    raw = (ROOT / name).read_bytes()
    if name.endswith(".gz"):
        raw = gzip.decompress(raw)
    html = raw.decode("utf-8")
    if name == "deklaracja.html.gz":
        # Remove the internal preview-only warning from the print-ready member declaration.
        html = re.sub(
            r"Wzór\s+deklaracji\s+członkowskiej,\s*zgody\s+na\s+wykorzystanie\s+wizerunku\s+i\s+informacji\s+RODO\.\s*Wzór\s+do\s+wglądu\s*[—–-]\s*nie\s*przesyłaj\s+tutaj\s+danych\s+osobowych\s+ani\s+podpisanego\s+formularza\.",
            "",
            html,
            flags=re.IGNORECASE,
        )
    return html

def render(source_name, output_name, expected_text):
    html = read_html(source_name)
    if "</head>" not in html:
        raise RuntimeError(f"Missing head element in {source_name}")
    html = html.replace("</head>", f"<style>{PRINT_CSS}</style></head>", 1)
    output = OUT / output_name
    HTML(string=html, base_url=str(ROOT)).write_pdf(output)
    reader = PdfReader(str(output))
    text = "\\n".join(page.extract_text() or "" for page in reader.pages)
    if not reader.pages or expected_text not in text:
        raise RuntimeError(f"PDF validation failed for {output_name}")
    if output_name == "deklaracja-osoby-trenujacej.pdf" and "Wzór deklaracji członkowskiej" in text:
        raise RuntimeError("The preview-only warning must not appear in the printable declaration PDF")
    print(f"{output_name}: {len(reader.pages)} pages, {output.stat().st_size} bytes")

render("safeguarding.html", "standardy-ochrony-maloletnich.pdf", "STANDARDY OCHRONY MAŁOLETNICH")
render("statut.html.gz", "statut-klubu.pdf", "STATUT STOWARZYSZENIA")
render("deklaracja.html.gz", "deklaracja-osoby-trenujacej.pdf", "DEKLARACJA OSOBY TRENUJĄCEJ")
