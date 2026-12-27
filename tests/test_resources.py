import os

import pydot

from tfdiagrams import generate
from tfdiagrams.resources import RESOURCES_MAP


def test_every_mapped_resource_gets_an_icon():
    diagram = generate.Diagram.__new__(generate.Diagram)
    diagram.excludes = []
    problems = []
    with generate.BlankGraph():
        for resource, icon in RESOURCES_MAP.items():
            if icon is None:
                continue
            try:
                image = diagram.replace_node(pydot.Node(f'"{resource}.example"')).get_image()
            except Exception as error:
                problems.append(f'{resource}: {icon}: {error!r}')
                continue
            if not image or not os.path.isfile(image.strip('"')):
                problems.append(f'{resource}: {icon}: no icon file {image}')
    assert problems == []
