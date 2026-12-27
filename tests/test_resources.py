import os

import pydot
import pytest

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


@pytest.mark.parametrize('address, expected', [
    ('aws_vpc.main', 'aws_vpc'),
    ('data.aws_vpc.main', 'aws_vpc'),
    ('ephemeral.aws_secretsmanager_secret.main', 'aws_secretsmanager_secret'),
    ('module.network.aws_vpc.main', 'aws_vpc'),
    ('module.network.module.inner.data.aws_vpc.main', 'aws_vpc'),
    ('module.aws_s3_bucket.aws_vpc.main', 'aws_vpc'),
    ('module.data.aws_vpc.main', 'aws_vpc'),
    ('module.module.aws_vpc.main', 'aws_vpc'),
    ('terraform_data.aws_vpc', None),
    ('data.terraform_remote_state.aws_vpc', None),
    ('module.aws_vpc.terraform_data.main', None),
    ('module.outer.module.aws_vpc.terraform_data.aws_vpc', None),
    ('module.aws_vpc', None),
])
def test_the_icon_follows_the_resource_type(address, expected):
    diagram = generate.Diagram.__new__(generate.Diagram)
    diagram.excludes = []
    with generate.BlankGraph():
        image = diagram.replace_node(pydot.Node(f'"{address}"')).get_image()
        expected_image = expected and diagram.replace_node(pydot.Node(f'"{expected}.example"')).get_image()
    assert image == expected_image
