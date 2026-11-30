# tiny_debugger - diagnostic tests

Use :ReelocMarkdown to activate diagnostics and spelling

## Good text:

- [x] Add basic markdown viewer
- [x] Optimize tree-sitter node queries for faster python parsing

```python
# Not a heading should not be rendered
print("hello")
```

### Table 1
| Header 1 | Header 2 |
| --- | --- |
| cell 1 | cell 2 |

### Table 2
| Header 1 | Header 2 | Header 3 |
| --- | --- | --- |
| cell 1 xxxxxxxxxxxxxxxxxxxxxxx | cell 2 | cell 3 |

### Table delimiter content
| Header 1 | Header 2 |
| --- | --- |
| \| \| \| | cell 2 |

## Error flows:

kklsklsjfkl

Referred by :InspectTree as paragraph - can’t warn from AST info

| --- | --- |
| cell 1 | cell 2 |

Refered by :InspectTree as paragraph - can’t warn from AST info

| Header 1 | Header 2 |
| cell 1 | cell 2 |


| Col 1 | Col 2 |
| --- | --- |
| only one cell here |

`````python
# should warn ?
```

```python
print("hello")
