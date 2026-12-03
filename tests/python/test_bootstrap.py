import subprocess

import bootstrap


def test_parse_set_output_skips_per_drive_entries_and_keeps_equals_in_values():
    text = "=C:=C:\\work\nPATH=C:\\a;C:\\b\nINCLUDE=x\nODD=a=b\nnot a variable\n"
    assert bootstrap.parse_set_output(text) == {"PATH": "C:\\a;C:\\b", "INCLUDE": "x", "ODD": "a=b"}


def test_find_vcvars_uses_the_install_vswhere_reports(tmp_path):
    vswhere = tmp_path / "vswhere.exe"
    vswhere.write_text("")
    install = tmp_path / "VS2022"
    vcvars = install / "VC" / "Auxiliary" / "Build" / "vcvars64.bat"
    vcvars.parent.mkdir(parents=True)
    vcvars.write_text("")
    seen = []

    def runner(args, text):
        seen.append(args)
        return f"{install}\n"

    assert bootstrap.find_vcvars(vswhere, runner) == vcvars
    assert bootstrap.VC_TOOLS_COMPONENT in seen[0]  # only installs that have the C++ tools


def test_find_vcvars_returns_none_without_vswhere_or_cpp_tools(tmp_path):
    assert bootstrap.find_vcvars(tmp_path / "missing.exe") is None
    vswhere = tmp_path / "vswhere.exe"
    vswhere.write_text("")
    assert bootstrap.find_vcvars(vswhere, lambda args, text: "") is None
    assert bootstrap.find_vcvars(vswhere, lambda args, text: f"{tmp_path / 'NoVC'}\n") is None

    def failing(args, text):
        raise subprocess.CalledProcessError(1, args)

    assert bootstrap.find_vcvars(vswhere, failing) is None
