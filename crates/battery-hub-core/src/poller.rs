use crate::types::{DeviceView, SortMode};

/// Sort devices for display: Urgent (lowest draining first, then charging, then unknown/offline)
/// or Manual (user's drag-and-drop `order`).
pub fn sort_device_views(views: &mut [DeviceView], mode: &SortMode) {
    match mode {
        SortMode::Manual => {
            views.sort_by_key(|v| (v.record.order, v.display_name.clone()));
        }
        SortMode::Urgent => {
            views.sort_by(|a, b| {
                let rank = |v: &DeviceView| -> u8 {
                    if v.record.status != "ok" {
                        return 3;
                    }
                    let Some(r) = v.record.last_reading.as_ref() else {
                        return 2;
                    };
                    if r.charging.unwrap_or(false) { 1 } else { 0 }
                };
                let level = |v: &DeviceView| -> u8 {
                    v.record.last_reading.as_ref().map(|r| r.capacity).unwrap_or(0)
                };
                rank(a)
                    .cmp(&rank(b))
                    .then_with(|| level(a).cmp(&level(b)))
                    .then_with(|| a.record.order.cmp(&b.record.order))
            });
        }
    }
}
