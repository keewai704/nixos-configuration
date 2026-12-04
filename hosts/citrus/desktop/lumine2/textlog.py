from lumine2_client import step_log

OMITTED = ("processed_frame", "system_message")
_original = step_log.format_record


def _text_only(record, step, action_observation_index):
    row = _original(record, step, action_observation_index)
    for key in OMITTED:
        row.pop(key, None)
    return row


def install():
    step_log.format_record = _text_only
