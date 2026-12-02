import pytest

from levelpath_pipeline.lua_literal import LuaParseError, parse


def test_scalars():
    assert parse("nil") is None
    assert parse("true") is True
    assert parse("false") is False
    assert parse("42") == 42
    assert parse("-7") == -7
    assert parse("51.94") == 51.94
    assert parse("1e3") == 1000.0
    assert parse("0x10") == 16


def test_large_integers_stay_exact():
    assert parse("8589934770") == 8589934770
    assert parse("9007199254740993") == 9007199254740993  # beyond 2^53


def test_strings_and_escapes():
    assert parse('"Sharptalon\'s Claw"') == "Sharptalon's Claw"
    assert parse("'say \"hi\"'") == 'say "hi"'
    assert parse(r'"a\nb\tc\\d"') == "a\nb\tc\\d"
    assert parse(r'"\0\65\127"') == "\x00A\x7f"
    assert parse("[[long\nstring]]") == "long\nstring"
    assert parse("[==[with ]] inside]==]") == "with ]] inside"


def test_positional_table_keeps_nil_holes_and_drops_trailing_nils():
    assert parse("{nil,nil,{16305}}") == [None, None, [16305]]
    assert parse("{1,nil,3,nil,nil}") == [1, None, 3]
    assert parse("{}") == []


def test_keyed_and_mixed_tables():
    assert parse("{[17]={{51.94,30.31}}}") == {17: [[51.94, 30.31]]}
    assert parse("{a=1, b='x'}") == {"a": 1, "b": "x"}
    assert parse("{10,nil,[5]=50,name=1}") == {1: 10, 5: 50, "name": 1}


def test_comments_and_separators():
    assert parse("{ 1; 2, -- comment\n 3 --[[ block ]] }") == [1, 2, 3]


@pytest.mark.parametrize("bad", ["", "{1,2", "foo", "{1 2}", '"unterminated', "1 2", "{[1]=}", '"bad\\q"'])
def test_errors(bad):
    with pytest.raises(LuaParseError):
        parse(bad)
