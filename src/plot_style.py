"""Shared matplotlib look for every chart in the project."""
import matplotlib.pyplot as plt

BLUE, ORANGE, AQUA, YELLOW = "#257de0", "#f47230", "#00b894", "#f2a600"
INK, MUTED, GRID = "#191919", "#666666", "#e6e6e6"


def apply():
    plt.rcParams.update({
        "figure.dpi": 110, "savefig.dpi": 150, "savefig.bbox": "tight",
        "font.size": 10, "axes.titlesize": 12, "axes.titleweight": "bold",
        "axes.titlelocation": "left", "axes.edgecolor": GRID, "axes.labelcolor": MUTED,
        "axes.spines.top": False, "axes.spines.right": False,
        "axes.grid": True, "grid.color": GRID, "grid.linewidth": 0.8,
        "xtick.color": MUTED, "ytick.color": MUTED, "text.color": INK,
        "legend.frameon": False, "lines.linewidth": 2,
    })


def note(ax, text):
    """Small source / caption line under the plot."""
    ax.annotate(text, xy=(0, -0.16), xycoords="axes fraction", fontsize=8, color=MUTED, va="top")
