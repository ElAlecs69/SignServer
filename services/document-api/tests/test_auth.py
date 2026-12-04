import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from auth_policy import is_allowed_institutional_email  # noqa: E402
from local_auth import hash_password, verify_password  # noqa: E402

DOMAINS = ("alumno.uaemex.mx", "uaemex.mx")


def test_correo_institucional_valido():
    assert is_allowed_institutional_email("Ana@Alumno.UAEMEX.mx ", DOMAINS)


def test_correo_externo_rechazado():
    assert not is_allowed_institutional_email("ana@gmail.com", DOMAINS)


def test_correo_malformado_rechazado():
    for bad in ["", "sin-arroba", "@uaemex.mx", "a@b@uaemex.mx", "ana@"]:
        assert not is_allowed_institutional_email(bad, DOMAINS)


def test_hash_y_verificacion_de_contrasena():
    stored = hash_password("Secreta-123")
    assert stored.startswith("pbkdf2_sha256$")
    assert "Secreta-123" not in stored
    assert verify_password("Secreta-123", stored)
    assert not verify_password("otra", stored)


def test_hash_usa_sal_distinta():
    assert hash_password("x") != hash_password("x")


def test_verificacion_robusta_ante_basura():
    assert not verify_password("x", None)
    assert not verify_password("x", "no-es-un-hash")
