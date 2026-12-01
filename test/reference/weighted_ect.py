# Regenerate the reference in test_euler_images.jl using pyECT 1.0.1.
# https://github.com/compTAG/pyECT/tree/9ac0bdff3ed9f6a34e8415bd4040b036ecc4d5df
import torch
from pyect.wect import WECT

vertices = torch.tensor([[-2., 0.], [0., 0.], [0., 2.], [1., 0.]])
dirs = torch.tensor([[1., 0.], [0., 1.], [-1., 0.]])
edges = torch.tensor([[0, 1], [0, 2], [1, 2]])
triangles = torch.tensor([[0, 1, 2]])
wect = WECT(dirs, 5)  # [-2, -1, 0, 1, 2] since the maximum vertex norm is 2
for v, e, f in [([1.] * 4, [1.] * 3, [1.]),
                ([.5, 1.25, -.375, .75], [.125, 1., -.5], [.25])]:
    data = [(vertices, torch.tensor(v)), (edges, torch.tensor(e)),
            (triangles, torch.tensor(f))]
    print(wect(data).T.tolist())
