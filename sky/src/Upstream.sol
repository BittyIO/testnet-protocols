// SPDX-License-Identifier: AGPL-3.0-or-later
// Pins the unmodified USDS, sUSDS and LitePSM sources to 0.8.21, the compiler mainnet's USDS/sUSDS used.
pragma solidity 0.8.21;

import {Usds} from "usds/Usds.sol";
import {UsdsJoin} from "usds/UsdsJoin.sol";
import {SUsds} from "susds/SUsds.sol";
import {DssLitePsm} from "dss-lite-psm/DssLitePsm.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
