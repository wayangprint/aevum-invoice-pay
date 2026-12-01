// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title PayeeRegistry — minimal name → address registry (Confirmation of Payee)
/// @notice Own implementation for the Aevum Builder Challenge #1.
/// @dev This is NOT the official ERC-8004 registry: QDay has not published an
///      ERC-8004 registry address. Names are unique (one name → one address) so a
///      payer can verify "paying to [name]" before confirming a payment.
contract PayeeRegistry {
    uint256 public constant MAX_NAME_LENGTH = 64;

    mapping(address => string) private _nameOf;
    mapping(bytes32 => address) private _addressOfName;

    event NameRegistered(address indexed account, string name);
    event NameRemoved(address indexed account, string name);

    error EmptyName();
    error NameTooLong();
    error NameTaken();
    error NoNameRegistered();

    /// @notice Register (or update) a display name for the caller's address.
    /// @dev A name must be non-empty, at most 64 bytes, and not owned by another
    ///      address. Re-registering frees the caller's previous name.
    function register(string calldata name) external {
        bytes memory nameBytes = bytes(name);
        if (nameBytes.length == 0) revert EmptyName();
        if (nameBytes.length > MAX_NAME_LENGTH) revert NameTooLong();
        bytes32 nameHash = keccak256(nameBytes);
        address owner = _addressOfName[nameHash];
        if (owner != address(0) && owner != msg.sender) revert NameTaken();

        string memory oldName = _nameOf[msg.sender];
        if (bytes(oldName).length > 0) {
            delete _addressOfName[keccak256(bytes(oldName))];
        }
        _nameOf[msg.sender] = name;
        _addressOfName[nameHash] = msg.sender;
        emit NameRegistered(msg.sender, name);
    }

    /// @notice Remove the caller's registered name, freeing it for others.
    function unregister() external {
        string memory oldName = _nameOf[msg.sender];
        if (bytes(oldName).length == 0) revert NoNameRegistered();
        delete _addressOfName[keccak256(bytes(oldName))];
        delete _nameOf[msg.sender];
        emit NameRemoved(msg.sender, oldName);
    }

    /// @notice Resolve an address to its registered name ("" if none).
    function resolve(address account) external view returns (string memory) {
        return _nameOf[account];
    }

    /// @notice Reverse lookup: name → address (address(0) if unregistered).
    function addressOf(string calldata name) external view returns (address) {
        return _addressOfName[keccak256(bytes(name))];
    }

    /// @notice True if the address has a registered name.
    function isRegistered(address account) external view returns (bool) {
        return bytes(_nameOf[account]).length > 0;
    }
}
