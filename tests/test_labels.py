import pydot
import pytest

from tfdiagrams import generate

LONG = 'aws_ec2_transit_gateway_vpc_attachment.a'
SHORT = 'aws_elb.lb'
# How many inches the first line of LONG is wider than its icon in the Docker image's font: 343 pixels at 96 dpi.
OVERFLOW = 343 / 96 - 1.4


@pytest.fixture
def draw(tmp_path):
    def draw(dot):
        output = tmp_path / 'graph.dot'
        generate.Diagram(dot, outformat='raw', filename=str(output))
        (graph,) = pydot.graph_from_dot_file(str(output))
        return graph
    return draw


def side_padding(graph):
    return float(graph.get_pad().strip('"').split(',')[0])


def test_long_labels_get_room_between_ranks_and_at_the_sides(draw):
    graph = draw(f'digraph {{ "{LONG}"; "{SHORT}"; "{LONG}" -> "{SHORT}"; }}')
    assert float(graph.get_ranksep()) >= OVERFLOW
    assert side_padding(graph) >= OVERFLOW / 2


def test_long_labels_in_a_module_get_room_inside_its_box(draw):
    graph = draw(f'''digraph {{
        subgraph "cluster_module.a" {{ label = "module.a"; "module.a.{LONG}"; }}
        subgraph "cluster_module.b" {{ label = "module.b"; "module.b.{SHORT}"; }}
    }}''')
    margins = {s.get_name().strip('"'): s.get_margin() for s in graph.get_subgraph_list()}
    assert float(margins['cluster_module.a']) / 72 >= OVERFLOW / 2
    assert margins['cluster_module.b'] is None
    assert float(graph.get_ranksep()) >= OVERFLOW


@pytest.mark.parametrize('node', [SHORT, 'aws_a_resource_type_without_an_icon_and_with_a_long_name.a'])
def test_labels_that_fit_leave_the_layout_as_it_is(draw, node):
    graph = draw(f'digraph {{ "{node}"; }}')
    assert graph.get_ranksep() is None
    assert graph.get_pad() is None


# The widths in pixels at 96 dpi, measured in the Docker image.
@pytest.mark.parametrize('line, pixels', [
    ('aws_ec2_transit_gateway_vpc_attachment', 343),
    ('.PRODUCTION_WAREHOUSE_MAIN_WWW', 345),
    ('.本番環境の注文データを保存する置き場所', 327),
])
def test_the_estimated_width_covers_the_drawn_line(line, pixels):
    assert pixels / 96 <= generate.text_width(line) <= pixels / 96 * 1.25
