import assert from 'node:assert/strict'
import { fileURLToPath } from 'node:url'
import { readFileSync } from 'node:fs'
import { spawnSync } from 'node:child_process'
import { createContract as published, ERC20, SimpleContract } from '@tevm/contract'

const version = url => JSON.parse(readFileSync(url, 'utf8')).version
assert.equal(version(new URL('node_modules/@tevm/contract/package.json', import.meta.url)), '1.0.1')
assert.equal(version(new URL('package.json', new URL(process.argv[2], import.meta.url))), '2.0.0')
const { createContract: workspace } = await import(process.argv[2])
const references = { npm_1_0_1: published, workspace_2_0_0: workspace }
const cases = []
const expected = []

function collect(signatures, lookups, abi) {
  for (const [reference, create] of Object.entries(references)) {
    const contract = create({ humanReadableAbi: signatures, abi })
    for (const [kind, name] of lookups) {
      const index = kind === 'event' ? contract.events : contract[kind]
      const value = Object.hasOwn(index, name) ? index[name]() : null
      cases.push({ reference, kind, name, signatures, abi })
      expected.push(value)
    }
  }
}

// Each permutation changes the declaration that wins in the 1.0.1 display.
const types = ['bytes32', 'uint256', '(uint256 id, address owner)[]', 'address', 'string']
for (const type of types) {
  const records = [
    'error Paused()',
    'function quote() view returns (uint256)',
    'event quote(address indexed owner)',
    'function quote(address to) payable',
    'function quote(bytes32 topic, uint256 amount)',
    'error Invalid(uint256 id)',
    'function quote(' + type + ' input) pure returns (bool)',
    'event quote(' + type + ' value)',
    'function extra() view',
  ]
  for (let i = 0; i < records.length; i++) {
    const ordered = records.slice(i).concat(records.slice(0, i))
    for (const list of [ordered, ordered.toReversed()]) {
      collect(list, [
        ['read', 'quote'], ['write', 'quote'], ['event', 'quote'],
        ['read', 'extra'], ['write', 'extra'], ['event', 'Paused'],
      ])
    }
  }
}

for (const token of [ERC20, SimpleContract]) {
  const lookups = [
    ...Object.keys(token.read).map(name => ['read', name]),
    ...Object.keys(token.write).map(name => ['write', name]),
    ...Object.keys(token.events).map(name => ['event', name]),
  ]
  assert.ok(lookups.length > 0)
  collect(token.humanReadableAbi, lookups)
  console.log(token.name, lookups.length, 'actions per reference')
}

collect(['function __proto__(bytes32 id) view returns (bool)', 'function toString() pure returns (string)'], [
  ['read', '__proto__'], ['read', 'toString'], ['write', 'toString'],
])
const structured = [
  { name: 'Mint', type: 'event', anonymous: true, inputs: [{ name: 'owner', type: 'address', indexed: true }] },
  { name: 'Mint', type: 'event', anonymous: false, inputs: [{ name: 'id', type: 'uint256', indexed: false }] },
  { name: 'Log', type: 'event', anonymous: true, inputs: [] },
  {
    name: 'item', type: 'function', stateMutability: 'view', constant: true, payable: false, inputs: [],
    outputs: [{ name: 'record', type: 'tuple', internalType: 'struct Item', components: [
      { name: 'id', type: 'uint256', internalType: 'uint256' },
      { name: 'owner', type: 'address', internalType: 'address payable' },
    ] }],
  },
  { name: 'set', type: 'function', stateMutability: 'payable', constant: false, payable: true, inputs: [], outputs: [] },
  { name: 'Missing', type: 'error', inputs: [] },
]
for (const abi of [structured, structured.toReversed()]) {
  collect(undefined, [['read', 'item'], ['write', 'set'], ['event', 'Mint'], ['event', 'Log']], abi)
}

const fixture = fileURLToPath(new URL('../zig-out/bin/contract-fixture', import.meta.url))
const child = spawnSync(fixture, [], {
  input: JSON.stringify(cases),
  encoding: 'utf8',
  maxBuffer: 16 * 1024 * 1024,
})
if (child.error) throw child.error
assert.equal(child.status, 0, child.stderr)
const actual = child.stdout.trimEnd().split('\n').map(line => JSON.parse(line))
assert.equal(actual.length, cases.length)
const wire = JSON.parse(JSON.stringify(expected))
for (const [i, entry] of actual.entries()) {
  try {
    assert.deepStrictEqual(entry, wire[i])
  } catch (error) {
    console.error('Mismatch at case', i, cases[i])
    throw error
  }
}
assert.notDeepEqual(actual[0], actual[6])
assert.notDeepEqual(actual[2], actual[8])
console.log('Passed', actual.length, 'action comparisons including', actual.filter(x => x === null).length, 'missing actions')
