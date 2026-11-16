"""The algorithm revision required by the frozen native integration.

These are deployment compatibility requirements, not a claim that the model
produces correct results. Research endpoints remain available outside the worker.
"""
POLICY = 'EXPERIENCE_HIGHLIGHTS_NATURAL_COPY_V08'
SCHEMA = 'DIARY_ONE_X02_PRODUCT_PREVIEW_V01'
REVISION = 'REGION_ACTIVITY_THEME_GROUPS_V08_R6_06'
PREVIEW_PATH = '/x02/v0.4.1/preview'


def supports_native_algorithm(body):
    return (isinstance(body, dict) and body.get('modelReady') is True and
            body.get('editorPolicy') == POLICY and body.get('schemaVersion') == SCHEMA and
            body.get('editorRevision') == REVISION and
            body.get('previewPath') == PREVIEW_PATH)
