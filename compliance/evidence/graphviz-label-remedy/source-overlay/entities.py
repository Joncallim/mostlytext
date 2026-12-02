#!/usr/bin/env python3

"""entities.h generator"""

import re
import sys
import textwrap
from pathlib import Path

# Read the published HTML 4.0 entity sets in their original form.
entity: dict[str, str] = {}
declaration = re.compile(rb'<!ENTITY\s+([^\s]+)\s+CDATA\s+"&#(\d+);"')
for name in ("HTMLlat1.ent", "HTMLsymbol.ent", "HTMLspecial.ent"):
    data = Path(__file__).with_name(name).read_bytes()
    for line in data.splitlines():
        if match := declaration.match(line):
            name, value = (part.decode("ascii") for part in match.groups())
            if name in entity:
                raise ValueError(f"Repeated HTML entity: {name}")
            entity[name] = value
entity_name_length_max = max(map(len, entity))

with open(sys.argv[1], "wt", encoding="utf-8") as f:
    f.write(
        textwrap.dedent(
            f"""\
    /// @file
    /// @ingroup common_utils
    /*
     * Generated file - do not edit directly.
     *
     * This file was generated from:
     *       http://www.w3.org/TR/REC-html40/sgml/entities.html
     * by means of the script:
     *       {Path(__file__).name}
     */

    #ifdef __cplusplus
    extern "C" {{
    #endif

    static const struct entities_s {{
    	char	*name;
    	int	value;
    }} entities[] = {{
    """
        )
    )
    for name, val in sorted(list(entity.items())):
        f.write(f'	{{"{name}", {val}}},\n')
    f.write(
        textwrap.dedent(
            f"""\
    }};

    #define ENTITY_NAME_LENGTH_MAX {entity_name_length_max}
    #define NR_OF_ENTITIES (sizeof(entities) / sizeof(entities[0]))

    #ifdef __cplusplus
    }}
    #endif
    """
        )
    )
