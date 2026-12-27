"""Browser UI for running the project's MAC photo comparison on an upload."""

from __future__ import annotations

import csv
import io

import cv2
import numpy as np
import streamlit as st

from photo_mac_comparison import MASKS, convolution, display_edges


MODE_NAMES = {
    "00": "Exact MAC",
    "01": "Approximate MAC · discard 1 product LSB",
    "10": "Approximate MAC · discard 2 product LSBs",
    "11": "Approximate MAC · discard 3 product LSBs",
}


def png_bytes(image: np.ndarray) -> bytes:
    ok, encoded = cv2.imencode(".png", image)
    if not ok:
        raise ValueError("Could not encode the result image.")
    return encoded.tobytes()


st.set_page_config(page_title="MAC EdgeAI | Image Lab", page_icon="🔬", layout="wide")
st.title("MAC EdgeAI · Image Lab")
st.write("Upload a photo to run the project's 3×3 Sobel-style convolution through all four MAC precision modes.")
st.info("This is the laptop software MAC demonstration. It does not run the uploaded image through the FPGA or perform person detection.")

upload = st.file_uploader("Choose an image", type=["png", "jpg", "jpeg", "bmp", "webp"])
if upload is not None:
    raw = np.frombuffer(upload.getvalue(), dtype=np.uint8)
    image = cv2.imdecode(raw, cv2.IMREAD_COLOR)
    if image is None:
        st.error("That file could not be decoded as an image.")
        st.stop()

    height, width = image.shape[:2]
    st.caption(f"{upload.name} · {width} × {height} pixels")
    st.image(cv2.cvtColor(image, cv2.COLOR_BGR2RGB), caption="Uploaded image", use_container_width=True)

    if st.button("Run MAC calculations", type="primary"):
        gray = cv2.cvtColor(image, cv2.COLOR_BGR2GRAY)
        results = {mode: convolution(gray, mode) for mode in MASKS}
        exact = results["00"]
        rows = []
        for mode in MASKS:
            difference = np.abs(results[mode] - exact)
            rows.append({
                "mode": mode,
                "precision": MODE_NAMES[mode],
                "mac_output_min": int(results[mode].min()),
                "mac_output_max": int(results[mode].max()),
                "mean_abs_difference_vs_exact": float(difference.mean()),
                "changed_output_pixels_vs_exact": int(np.count_nonzero(difference)),
            })

        st.subheader("Results")
        st.write("Each mode processes the same grayscale image with the RTL product-LSB masking rule. Difference metrics use mode 00 as the exact reference.")
        st.dataframe(rows, hide_index=True, use_container_width=True)

        csv_buffer = io.StringIO()
        writer = csv.DictWriter(csv_buffer, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)
        st.download_button("Download measurements (CSV)", csv_buffer.getvalue(), "mac_comparison.csv", "text/csv")

        columns = st.columns(4)
        for column, mode in zip(columns, MASKS):
            output = display_edges(results[mode])
            column.image(output, caption=f"Mode {mode} · {MODE_NAMES[mode]}", use_container_width=True)
            column.download_button(
                f"Download mode {mode}", png_bytes(output), f"mac_mode_{mode}.png", "image/png",
                key=f"download_{mode}",
            )

        st.caption("The displayed edge images clip absolute convolution values to 0–255 for viewing. Metrics above use the signed convolution outputs.")
else:
    st.write("Supported formats: PNG, JPG, JPEG, BMP, and WebP.")
