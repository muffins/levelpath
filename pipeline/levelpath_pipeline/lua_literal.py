"""Parse Lua literal expressions (tables, strings, numbers, booleans, nil) into Python values.

This reads data files without executing them. Tables become:
  * a list when they hold only positional values (nil holes become None, trailing nils dropped)
  * a dict otherwise (positional values keyed by their 1-based index)
"""

from __future__ import annotations

import re

_NUMBER = re.compile(r"-?(?:0[xX][0-9a-fA-F]+|(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)")
_NAME = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")
_ESCAPES = {"n": "\n", "t": "\t", "r": "\r", "a": "\a", "b": "\b", "f": "\f", "v": "\v",
            "\\": "\\", '"': '"', "'": "'", "\n": "\n"}


class LuaParseError(ValueError):
    pass


class _Parser:
    def __init__(self, text: str):
        self.text = text
        self.pos = 0

    def error(self, message: str) -> LuaParseError:
        line = self.text.count("\n", 0, self.pos) + 1
        return LuaParseError(f"{message} at line {line}, offset {self.pos}")

    def skip(self) -> None:
        text, n = self.text, len(self.text)
        while self.pos < n:
            ch = text[self.pos]
            if ch in " \t\r\n":
                self.pos += 1
            elif text.startswith("--", self.pos):
                long = re.match(r"--\[(=*)\[", text[self.pos:])
                if long:
                    close = "]" + long.group(1) + "]"
                    end = text.find(close, self.pos + len(long.group(0)))
                    if end < 0:
                        raise self.error("unterminated long comment")
                    self.pos = end + len(close)
                else:
                    end = text.find("\n", self.pos)
                    self.pos = n if end < 0 else end + 1
            else:
                break

    def peek(self) -> str:
        self.skip()
        return self.text[self.pos] if self.pos < len(self.text) else ""

    def expect(self, ch: str) -> None:
        if self.peek() != ch:
            raise self.error(f"expected {ch!r}")
        self.pos += 1

    def value(self):
        ch = self.peek()
        if ch == "":
            raise self.error("unexpected end of input")
        if ch == "{":
            return self.table()
        if ch in "\"'":
            return self.string()
        if ch == "[" and re.match(r"\[=*\[", self.text[self.pos:]):
            return self.long_string()
        m = _NUMBER.match(self.text, self.pos)
        if m and (ch.isdigit() or ch in "-."):
            self.pos = m.end()
            token = m.group(0)
            if token.lower().lstrip("-").startswith("0x"):
                return int(token, 16)
            if re.fullmatch(r"-?\d+", token):
                return int(token)  # exact, even beyond 2^53
            return float(token)
        m = _NAME.match(self.text, self.pos)
        if m:
            word = m.group(0)
            self.pos = m.end()
            if word == "nil":
                return None
            if word == "true":
                return True
            if word == "false":
                return False
            raise self.error(f"unexpected name {word!r} (only literals are supported)")
        raise self.error(f"unexpected character {ch!r}")

    def string(self) -> str:
        quote = self.text[self.pos]
        self.pos += 1
        out = []
        text = self.text
        while True:
            if self.pos >= len(text):
                raise self.error("unterminated string")
            ch = text[self.pos]
            if ch == quote:
                self.pos += 1
                return "".join(out)
            if ch == "\n":
                raise self.error("newline in string")
            if ch == "\\":
                nxt = text[self.pos + 1] if self.pos + 1 < len(text) else ""
                if nxt.isdigit():
                    digits = re.match(r"\d{1,3}", text[self.pos + 1:]).group(0)
                    out.append(chr(int(digits)))
                    self.pos += 1 + len(digits)
                    continue
                if nxt not in _ESCAPES:
                    raise self.error(f"unknown escape \\{nxt}")
                out.append(_ESCAPES[nxt])
                self.pos += 2
                continue
            out.append(ch)
            self.pos += 1

    def long_string(self) -> str:
        m = re.match(r"\[(=*)\[", self.text[self.pos:])
        close = "]" + m.group(1) + "]"
        start = self.pos + len(m.group(0))
        end = self.text.find(close, start)
        if end < 0:
            raise self.error("unterminated long string")
        self.pos = end + len(close)
        body = self.text[start:end]
        return body[1:] if body.startswith("\n") else body

    def table(self):
        self.expect("{")
        positional: list = []
        keyed: dict = {}
        while True:
            ch = self.peek()
            if ch == "}":
                self.pos += 1
                break
            if ch == "[" and not re.match(r"\[=*\[", self.text[self.pos:]):
                self.pos += 1
                key = self.value()
                self.expect("]")
                self.expect("=")
                keyed[key] = self.value()
            else:
                m = _NAME.match(self.text, self.pos)
                after = self.text[m.end():].lstrip() if m else ""
                if m and after.startswith("=") and not after.startswith("=="):
                    self.pos = m.end()
                    self.expect("=")
                    keyed[m.group(0)] = self.value()
                else:
                    positional.append(self.value())
            sep = self.peek()
            if sep in ",;":
                self.pos += 1
            elif sep != "}":
                raise self.error("expected ',' or '}' in table")
        while positional and positional[-1] is None:
            positional.pop()
        if not keyed:
            return positional
        result = {i + 1: v for i, v in enumerate(positional) if v is not None}
        result.update(keyed)
        return result


def parse(text: str):
    """Parse one Lua literal expression. Raises LuaParseError on anything else."""
    parser = _Parser(text)
    value = parser.value()
    if parser.peek() != "":
        raise parser.error("unexpected trailing text")
    return value
