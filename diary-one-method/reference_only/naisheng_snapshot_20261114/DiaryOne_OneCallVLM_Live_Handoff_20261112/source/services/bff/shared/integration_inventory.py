"""Discover actual public routes, internal algorithm paths and worker modules.

No server startup, database connection or model inference is performed. A new
endpoint/worker must acquire an explicit integration decision in the manifest.
"""
import ast
from pathlib import Path

SERVICE = Path(__file__).resolve().parents[1]
REPOSITORY = SERVICE.parents[1]
MANIFEST = REPOSITORY / 'docs/native-backend-capabilities.json'
ALGORITHM = SERVICE.parent / 'algorithm/algorithm/src/diary_one_ci'


def public_routes():
    from bff.main import app
    methods = {'get', 'post', 'put', 'patch', 'delete'}
    return sorted(f'{method.upper()} {path}' for path, item in app.openapi()['paths'].items()
                  for method in item if method in methods)


def worker_modules():
    return sorted(path.relative_to(SERVICE).as_posix() for path in (SERVICE / 'worker').rglob('*.py')
                  if path.name != '__init__.py')


def algorithm_paths():
    # OPTIONS uses the same allowlist as the handler. Resolve only literal path
    # constants, never import the model server or execute its module body.
    constants = {}
    for filename in ('x02.py', 'x01_server.py'):
        tree = ast.parse((ALGORITHM / filename).read_text(encoding='utf-8-sig'))
        for node in tree.body:
            if isinstance(node, ast.Assign):
                value = node.value
                literal = value.value if isinstance(value, ast.Constant) else constants.get(value.id) if isinstance(value, ast.Name) else None
                if isinstance(literal, str):
                    for target in node.targets:
                        if isinstance(target, ast.Name):
                            constants[target.id] = literal
    tree = ast.parse((ALGORITHM / 'x01_server.py').read_text(encoding='utf-8-sig'))
    options = next(node for node in ast.walk(tree) if isinstance(node, ast.FunctionDef) and node.name == 'do_OPTIONS')
    paths = set()
    for comparison in ast.walk(options):
        if not isinstance(comparison, ast.Compare):
            continue
        for values in comparison.comparators:
            if not isinstance(values, (ast.Tuple, ast.List)):
                continue
            for node in values.elts:
                value = node.value if isinstance(node, ast.Constant) else constants.get(node.id) if isinstance(node, ast.Name) else None
                if not isinstance(value, str) or not value.startswith('/'):
                    raise ValueError('Unresolved algorithm path in OPTIONS allowlist')
                paths.add(value)
    return sorted(paths)


def discovery():
    return {'bff': public_routes(), 'workers': worker_modules(), 'algorithm': algorithm_paths()}
