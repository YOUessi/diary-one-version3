from shared.algorithm_contract import supports_algorithm


def health(schema, policy, revision):
    return {
        "modelReady": True,
        "schemaVersion": schema,
        "editorPolicy": policy,
        "editorRevision": revision,
        "previewPath": "/x02/v0.4.1/preview",
    }


def test_direct_and_native_health_contracts_do_not_cross_admit():
    direct = health(
        "DIARY_ONE_DIRECT_VLM_CHAPTER_V01",
        "DIRECT_VLM_GLOBAL_EDITOR_V01",
        "DIRECT_VLM_V01",
    )
    native = health(
        "DIARY_ONE_X02_PRODUCT_PREVIEW_V01",
        "EXPERIENCE_HIGHLIGHTS_NATURAL_COPY_V08",
        "REGION_ACTIVITY_THEME_GROUPS_V08_R6_06",
    )
    assert supports_algorithm(direct, "direct_vlm")
    assert not supports_algorithm(direct, "native_v08")
    assert supports_algorithm(native, "native_v08")
    assert not supports_algorithm(native, "direct_vlm")
