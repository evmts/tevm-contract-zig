# Tevm contract actions for Zig

Find the ABI for a read, write or event before binding an address or encoding arguments. The same name can have several overloads. Tevm's registry package and monorepo expose different action metadata, so each call specifies the reference to follow.

## Try a read

Use Zig 0.17.1 on Linux.

```sh
git clone https://github.com/evmts/tevm-contract-zig.git
cd tevm-contract-zig
zig build test
zig build example
```

[The example](examples/read.zig) selects `balanceOf`. Its ABI contains the read function and the custom error `Frozen`. Its display list contains only the function signature. The write function `transfer` belongs to a different group.

## Use in a project

From your own Zig project, pin the revision you just tested. Replace the path in the first line with your checkout.

```sh
revision=$(git -C ../tevm-contract-zig rev-parse HEAD)
zig fetch --save=tevm_contract "https://github.com/evmts/tevm-contract-zig/archive/$revision.tar.gz"
```

Add the module to your executable in `build.zig` using your project's target and optimization settings.

```zig
const contract = b.dependency("tevm_contract", .{ .target = target, .optimize = optimize });
exe.root_module.addImport("tevm_contract", contract.module("tevm_contract"));
```

Call the selector with an allocator and a parsed ABI.

```zig
const contract = @import("tevm_contract");
var token = try contract.abitype.parseAbi(allocator, &.{
    "function balanceOf(address owner) view returns (uint256)",
    "error Frozen(address owner)",
});
defer token.deinit();
var read = try contract.select(allocator, .npm_1_0_1, token.value, .read, "balanceOf");
defer read.deinit();
const json = try read.toJson(allocator);
defer allocator.free(json);
```

Keep the original ABI alive until after you deinitialize the selection. The selection borrows nested parameter lists and strings from that ABI. The returned JSON has its own allocation.

## Choose the reference

| Caller | Matching declarations | Human-readable signatures |
|---|---|---|
| [Registry 1.0.1](https://www.npmjs.com/package/@tevm/contract/v/1.0.1) with `.npm_1_0_1` | All matching functions or the final matching event | Last matching declaration |
| [Workspace 2.0.0](https://github.com/evmts/tevm/tree/371087904845352fe578cee068d1a767676a5522/packages/contract) with `.workspace_2_0_0` | All matching functions or all matching events | All matching declarations |

Reads accept `view` and `pure`. Writes accept `payable` and `nonpayable`. Matching functions come first in declaration order, followed by every custom error in declaration order. Events omit errors. Matching is case sensitive. An absent group returns `error.UnknownAction`.

Supply validated items, such as the output of the pinned [abitype parser](https://github.com/smithersai/abitype-zig/tree/7a338579a4240f022eeb0c3add0ad4584d4b6a17). Its declaration, type, formatting and size limits apply. The selector scans the list at most twice. It does not validate the entire contract. Use the structured ABI for subscriptions. An anonymous event keeps its flag there. Its display signature cannot express that distinction.

This module covers the common ABI fields on unbound actions. Choosing an overload from argument values, encoding calldata, attaching metadata, deploying contracts and making network calls remain caller responsibilities.

## Compare against JavaScript

On Linux with Node 26.15.1, npm, curl and sha256sum, run from this repository.

```sh
zig build fixture
npm ci --prefix tests --ignore-scripts --no-fund --no-audit
npm --prefix tests run compare
```

The comparison uses the locked npm package and five source files plus the manifest from the pinned workspace. The script verifies the source checksums before import. Both implementations run against the locked utility packages. Tests compare the action objects, including missing actions, for rotated and reversed ABIs, nested tuples, ERC20 and SimpleContract. The fixture driver takes trusted generated test cases only.

## License

MIT. See [LICENSE](LICENSE).
