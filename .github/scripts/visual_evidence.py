"""Export only named Margen PNG attachments and record missing evidence."""

import argparse
import json
import re
import shutil
import subprocess
import tempfile
import zlib
from pathlib import Path


HANDOFF = {
    f"MargenVisual-{screen}-{appearance}-{state}"
    for screen in ("inicio", "biblioteca")
    for appearance in ("claro", "oscuro")
    for state in ("vacio", "documentos")
} | {"MargenVisual-inicio-claro-racha"}
OCR = "MargenOffline-ocr-antes-de-reconocer-fixture"
INTEGRATED = {"MargenOffline-" + suffix for suffix in (
    "apertura-componente", "inicio-biblioteca-predeterminada", "cuenta-sin-configurar",
    "biblioteca-epub-pdf-txt", "lector-scroll", "lector-paginas",
    "resaltado-en-lector-fixture", "indice", "marcadores-fixture", "resaltados-y-notas-fixture",
    "personalizacion", "temas-y-movimiento", "busqueda", "audio-sin-descarga",
    "ayuda-fragmento-sin-enviar", "repaso-sin-sesion", "pdf-original",
)} | {OCR}
V5 = {"MargenOffline-" + suffix for suffix in (
    "apertura-oscuro", "cuenta-oscuro", "lector-paginas-oscuro", "indice-oscuro",
    "ajustes-oscuro", "busqueda-oscuro", "audio-oscuro", "ayuda-fragmento-oscuro",
    "ayuda-editor-oscuro", "repaso-oscuro", "pdf-original-oscuro", "ocr-oscuro-fixture",
    "repaso-resultados-fixture", "repaso-resultados-oscuro-fixture",
)}
V5_1 = {"MargenOffline-" + suffix for suffix in (
    "lector-acciones-fragmento", "ajustes-muestras-de-tema", "repaso-lectura-guardada-fixture",
)}
V5_2 = {"MargenOffline-" + suffix for suffix in (
    "navegacion-repaso-oscuro", "navegacion-opaca", "navegacion-dynamic-type",
    "lector-sepia", "lector-seleccion-contextual", "lector-guia-linea-sepia",
    "escuchar-preparacion-fixture", "escuchar-reproduccion-fixture",
)}
V5_3 = {"MargenOffline-" + suffix for suffix in (
    "lector-guia-linea-claro", "lector-guia-linea-oscuro",
    "escuchar-pausa-fixture", "escuchar-error-fixture",
)}
V6 = {
    f"MargenOffline-v6-{screen}-{appearance}"
    for screen in ("inicio", "biblioteca", "repaso")
    for appearance in ("claro", "oscuro")
} | {"MargenOffline-v6-inicio-texto-grande"}
V6_1 = {f"MargenOffline-v61-repaso-final-{appearance}" for appearance in ("claro", "oscuro")}
V6_2 = {
    "MargenOffline-v62-inicio-final-texto-grande",
    "MargenOffline-v62-escuchar-texto-grande-fixture",
}
V7 = {"MargenOffline-v7-" + suffix for suffix in (
    "ayuda-pista-fixture", "ayuda-claro-fixture", "ayuda-explicacion-fixture",
    "ayuda-carga-fixture", "ayuda-error-fixture", "repaso-cuestionario-fixture",
    "repaso-cuestionario-texto-grande-fixture",
)}
V8 = {"MargenOffline-v8-lector-parrafo-explicito-fixture", "MargenOffline-v8-nota-detalle-fixture"}
V8_1_NARRATION = {
    "MargenOffline-v8-1-narracion-activa-fixture",
    "MargenOffline-v8-1-narracion-pausa-fixture",
    "MargenOffline-v8-1-narracion-seleccion-fixture",
    "MargenOffline-v8-1-narracion-seguimiento-fixture",
}
V8_1_REPASO = {"MargenOffline-v8-1-repaso-consentimiento-fixture"}
V8_2 = {"MargenOffline-v8-2-" + suffix for suffix in (
    "inicio-oscuro-contraste-fixture", "navegacion-claro", "navegacion-oscuro-contraste", "importacion-error-fixture",
)}
V8_3 = {f"MargenOffline-v8-3-{screen}-{appearance}"
        for screen in ("umbral", "historial", "estante", "navegacion", "folio")
        for appearance in ("claro", "oscuro")}
IMPORT_STORYBOARD = {f"MargenOffline-importacion-{screen}-{variant}"
                     for screen in ("opciones", "progreso")
                     for variant in ("claro", "oscuro", "texto-grande")} | {
    "MargenOffline-importacion-opciones-texto-grande-acciones",
}
DIAGNOSTIC_MODES = {"reader-regressions", "reader-experience"}
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
CAPTURE_CAPTION = re.compile(
    r"^(?P<name>[^_.]+)(?:__(?P<appearance>light|dark)__(?P<text_category>[^_.]+)"
    r"__(?P<contrast>normal|high)__(?P<transparency>standard|reduced)"
    r"(?:__(?P<transparency_source>system|fixture)__(?P<system_transparency>standard|reduced))?)?"
)
OFFLINE_OPERATIONS = {"MargenOffline-" + suffix for suffix in (
    "biblioteca-epub-pdf-txt", "lector-scroll", "lector-paginas", "lector-paginas-oscuro",
    "lector-sepia", "pdf-original", "pdf-original-oscuro", "v8-2-importacion-error-fixture",
)}


def valid_png(data):
    if not data.startswith(PNG_SIGNATURE):
        return False
    offset = len(PNG_SIGNATURE)
    has_image = False
    while offset + 12 <= len(data):
        size = int.from_bytes(data[offset:offset + 4], "big")
        end = offset + 12 + size
        if end > len(data):
            return False
        kind = data[offset + 4:offset + 8]
        if offset == len(PNG_SIGNATURE) and (kind != b"IHDR" or size != 13):
            return False
        if zlib.crc32(data[offset + 4:end - 4]) != int.from_bytes(data[end - 4:end], "big"):
            return False
        if kind == b"IDAT" and size:
            has_image = True
        if kind == b"IEND":
            return size == 0 and has_image and end == len(data)
        offset = end
    return False


def capture_metadata(name, traits, build):
    evidence = {
        "file": f"{name}.png",
        "state": name.split("-", 1)[1],
        "source": "uikit_xctest",
        "scenario": "offline_operation" if name in OFFLINE_OPERATIONS else "fixture",
        **traits,
    }
    if "-navegacion-" in name:
        sdk = str(build.get("sdk", "")).split(".", 1)[0]
        system = str(build.get("system_version", "")).split(".", 1)[0]
        if sdk.isdecimal() and system.isdecimal():
            evidence["navigation_material"] = (
                "uikit_ios26" if int(sdk) >= 26 and int(system) >= 26 else "compatibility"
            )
    return evidence


def collect_attachments(source, target, expected, build, evidence):
    manifest = source / "manifest.json"
    tests = json.loads(manifest.read_text())
    if not isinstance(tests, list):
        raise ValueError("Expected an XCResult attachment manifest with a list of tests")
    available = set()
    rejected = set()
    for test in tests:
        for attachment in test.get("attachments", []):
            caption = attachment["suggestedHumanReadableName"]
            match = CAPTURE_CAPTION.match(caption)
            if not match:
                continue
            traits = match.groupdict()
            name = traits.pop("name")
            if name not in expected or name in available:
                continue
            filename = Path(attachment["exportedFileName"])
            candidate = source / filename
            if filename.name != str(filename) or filename.suffix.lower() != ".png" or candidate.is_symlink() or not candidate.is_file():
                rejected.add(name)
                continue
            data = candidate.read_bytes()
            if not valid_png(data):
                rejected.add(name)
                continue
            (target / f"{name}.png").write_bytes(data)
            available.add(name)
            evidence[name] = capture_metadata(name, traits, build)
    return rejected - available


def xcresult(result, *command):
    return subprocess.run(
        ["xcrun", "xcresulttool", *command, "--path", str(result)],
        capture_output=True, text=True, check=True,
    ).stdout


def write_json(destination, value):
    destination.write_text(json.dumps(value, indent=2) + "\n")


def collect_diagnostics(result, work, target, mode):
    target.mkdir()
    errors = {}
    commands = {
        "summary.json": ("get", "test-results", "summary"),
        "tests.json": ("get", "test-results", "tests"),
    }
    activities = {
        "ocr": {"activities.json": "IntegratedOfflineCaptureTests/testCaptureOCR()"},
        "inspect": {"activities.json": "TabGeometryTests/testCaptureIntegratedOfflineSections()"},
        "reader-regressions": {
            "audio-activities.json": "TabGeometryTests/testSpeechPlayerKeepsStatusTimesAndControlsReadable()",
            "line-guide-activities.json": "ReaderExperienceCorrectionsTests/testLineGuideSnapsToRenderedRowsAcrossGapsScrollAndResize()",
        },
    }
    for filename, case in activities.get(mode, {}).items():
        commands[filename] = ("get", "test-results", "activities", "--test-id", case)
    for filename, command in commands.items():
        try:
            (target / filename).write_text(xcresult(result, *command))
        except subprocess.CalledProcessError as error:
            errors[filename] = error.stderr.strip() or f"xcresulttool exited {error.returncode}"

    source = work / "diagnostics"
    try:
        xcresult(result, "export", "diagnostics", "--output-path", str(source))
        # The raw bundle contains all device diagnostics. Share only crash
        # reports for the Margen process alongside the PNGs.
        for index, crash in enumerate(sorted(source.rglob("Margen*.ips")), start=1):
            if not crash.is_symlink() and crash.is_file():
                shutil.copyfile(crash, target / f"Margen-{index}.ips")
        for index, crash in enumerate(sorted(source.rglob("Margen*.crash")), start=1):
            if not crash.is_symlink() and crash.is_file():
                shutil.copyfile(crash, target / f"Margen-{index}.crash")
    except subprocess.CalledProcessError as error:
        errors["crash_reports"] = error.stderr.strip() or f"xcresulttool exited {error.returncode}"
    if errors:
        write_json(target / "unavailable.json", errors)


def expected_evidence(mode):
    if mode in DIAGNOSTIC_MODES:
        return set()
    if mode == "ocr":
        return {OCR}
    if mode == "visual":
        return INTEGRATED | V5 | V5_1 | V5_2 | V5_3 | V6 | V6_1 | V6_2 | V7 | V8 | V8_1_NARRATION | V8_1_REPASO | V8_2 | V8_3 | IMPORT_STORYBOARD
    if mode == "inspect":
        return HANDOFF | INTEGRATED
    return HANDOFF | INTEGRATED | V5 | V5_1 | V5_2 | V5_3 | V6 | V6_1 | V6_2 | V7 | V8 | V8_1_NARRATION | V8_1_REPASO | V8_2 | V8_3 | IMPORT_STORYBOARD


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("xcresult", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("build_info", type=Path)
    parser.add_argument("mode", choices=("full", "visual", "ocr", "inspect", *sorted(DIAGNOSTIC_MODES)))
    parser.add_argument("xctest_outcome")
    args = parser.parse_args()

    args.output.mkdir()
    shutil.copyfile(args.build_info, args.output / "BUILD-INFO.json")
    build = json.loads(args.build_info.read_text())
    evidence = {}
    expected = expected_evidence(args.mode)
    rejected = set()
    extraction_error = None
    with tempfile.TemporaryDirectory() as temporary:
        work = Path(temporary)
        attachments = work / "attachments"
        if expected:
            try:
                xcresult(args.xcresult, "export", "attachments", "--output-path", str(attachments))
                accepted = expected_evidence("full") if args.mode == "inspect" else expected
                rejected = collect_attachments(attachments, args.output, accepted, build, evidence)
            except subprocess.CalledProcessError as error:
                extraction_error = error.stderr.strip() or f"xcresulttool exited {error.returncode}"
            except (OSError, ValueError, TypeError, KeyError) as error:
                extraction_error = str(error)

        # Preserve the count if xcresulttool's manifest has a bad entry after valid ones.
        available = {image.stem for image in args.output.glob("*.png")}
        missing = expected - available
        status = "complete" if not missing else "partial" if available else "empty"
        write_json(args.output / "MANIFEST.json", {
            "status": status,
            "scope": args.mode,
            "xctest_outcome": args.xctest_outcome,
            "build": build,
            "evidence": [evidence[name] for name in sorted(evidence)],
            "available": sorted(f"{name}.png" for name in available),
            "missing": sorted(f"{name}.png" for name in missing),
            "rejected": sorted(f"{name}.png" for name in rejected),
            "extraction_error": extraction_error,
        })
        if args.xctest_outcome != "success" or args.mode in {"visual", "ocr"} | DIAGNOSTIC_MODES:
            collect_diagnostics(args.xcresult, work, args.output / "diagnostics", args.mode)

    if args.mode in DIAGNOSTIC_MODES:
        print(f"{args.mode}: XCTest {args.xctest_outcome}. No gallery requested.")
    else:
        print(f"Margen-Visual: {status} ({len(available)}/{len(expected | available)} PNGs)")
    if extraction_error:
        parser.exit(1, f"Could not extract XCTest attachments: {extraction_error}\n")
    if missing and args.xctest_outcome == "success":
        parser.exit(1, "XCTest passed but the requested gallery is incomplete. See MANIFEST.json.\n")


if __name__ == "__main__":
    main()
