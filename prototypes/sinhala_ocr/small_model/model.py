"""A small network that reads one line of print: a convolutional stem, then eight
blocks that look along the line, trained with CTC. It has 3.3 million parameters."""
import torch.nn as nn
import torch.nn.functional as F

HEIGHT = 48      # line pictures are scaled to this height
STEP = 4         # one output column for this many pixels of width
KERNELS = [7, 11, 15, 15, 21, 21, 15, 11]


def conv(inputs, outputs, stride):
    return nn.Sequential(nn.Conv2d(inputs, outputs, 3, stride, 1, bias=False),
                         nn.BatchNorm2d(outputs), nn.ReLU(inplace=True))


class Residual(nn.Module):
    def __init__(self, width):
        super().__init__()
        self.first = conv(width, width, 1)
        self.second = nn.Sequential(nn.Conv2d(width, width, 3, 1, 1, bias=False),
                                    nn.BatchNorm2d(width))

    def forward(self, x):
        return F.relu(x + self.second(self.first(x)))


class Along(nn.Module):
    """Mix neighbouring columns, then the channels of each column."""

    def __init__(self, width, kernel):
        super().__init__()
        self.layers = nn.Sequential(
            nn.Conv2d(width, width, (1, kernel), 1, (0, kernel // 2), groups=width, bias=False),
            nn.BatchNorm2d(width),
            nn.Conv2d(width, 2 * width, 1), nn.ReLU(inplace=True),
            nn.Conv2d(2 * width, width, 1, bias=False), nn.BatchNorm2d(width))

    def forward(self, x):
        return x + self.layers(x)


class LineReader(nn.Module):
    """Takes (batch, 1, 48, width) with paper at 1, returns (batch, classes, columns)."""

    def __init__(self, classes, width=288):
        super().__init__()
        self.stem = nn.Sequential(
            conv(1, 24, 2), conv(24, 48, 2), Residual(48),
            conv(48, 96, (2, 1)), Residual(96), conv(96, 160, (2, 1)),
            nn.Conv2d(160, width, (3, 1), bias=False), nn.BatchNorm2d(width), nn.ReLU(inplace=True))
        self.along = nn.Sequential(*[Along(width, kernel) for kernel in KERNELS])
        self.head = nn.Conv2d(width, classes, 1)

    def forward(self, x):
        return self.head(self.along(self.stem(x))).squeeze(2)
