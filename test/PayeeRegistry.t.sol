// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {PayeeRegistry} from "../src/PayeeRegistry.sol";

contract PayeeRegistryTest is Test {
    PayeeRegistry registry;
    address alice = address(0xA11CE);
    address bob = address(0xB0B);

    function setUp() public {
        registry = new PayeeRegistry();
    }

    function test_RegisterAndResolve() public {
        vm.prank(alice);
        registry.register("Alice Shop");
        assertEq(registry.resolve(alice), "Alice Shop");
        assertEq(registry.addressOf("Alice Shop"), alice);
        assertTrue(registry.isRegistered(alice));
    }

    function test_ResolveUnregisteredReturnsEmpty() public view {
        assertEq(registry.resolve(bob), "");
        assertEq(registry.addressOf("Nobody"), address(0));
        assertFalse(registry.isRegistered(bob));
    }

    function test_DuplicateNameReverts() public {
        vm.prank(alice);
        registry.register("Alice Shop");
        vm.prank(bob);
        vm.expectRevert(PayeeRegistry.NameTaken.selector);
        registry.register("Alice Shop");
    }

    function test_UpdateNameFreesOldName() public {
        vm.prank(alice);
        registry.register("Alice Shop");
        vm.prank(alice);
        registry.register("Alice Store");
        assertEq(registry.resolve(alice), "Alice Store");
        assertEq(registry.addressOf("Alice Shop"), address(0));
        assertEq(registry.addressOf("Alice Store"), alice);
        // Old name is free for someone else now.
        vm.prank(bob);
        registry.register("Alice Shop");
        assertEq(registry.addressOf("Alice Shop"), bob);
    }

    function test_EmptyNameReverts() public {
        vm.prank(alice);
        vm.expectRevert(PayeeRegistry.EmptyName.selector);
        registry.register("");
    }

    function test_LongNameReverts() public {
        vm.prank(alice);
        vm.expectRevert(PayeeRegistry.NameTooLong.selector);
        registry.register("This name is deliberately longer than sixty-four characters so it must revert");
    }

    function test_Unregister() public {
        vm.prank(alice);
        registry.register("Alice Shop");
        vm.prank(alice);
        registry.unregister();
        assertEq(registry.resolve(alice), "");
        assertEq(registry.addressOf("Alice Shop"), address(0));
        assertFalse(registry.isRegistered(alice));
    }

    function test_UnregisterWithoutNameReverts() public {
        vm.prank(alice);
        vm.expectRevert(PayeeRegistry.NoNameRegistered.selector);
        registry.unregister();
    }
}
