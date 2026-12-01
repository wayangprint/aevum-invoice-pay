// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @title MockTUSD8 — dev-only mock of the tUSD8 stablecoin (6 decimals)
/// @notice THIS IS A LOCAL TEST MOCK. It is NOT the real tUSD8 token deployed on
///         the QDay Aevum testnet (0x456569838f1d43009A91ebA4263147Afd7233483).
///         Anyone can mint — never deploy this to a network where real value exists.
///         Used only by `forge test`; the testnet deployment uses the real tUSD8.
contract MockTUSD8 is ERC20 {
    constructor() ERC20("TUSD8", "TUSD8") {
        _mint(msg.sender, 1_000_000 * 10 ** decimals());
    }

    function decimals() public pure override returns (uint8) {
        return 6;
    }

    /// @notice Mint test tokens to any address. Dev/test only.
    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}
